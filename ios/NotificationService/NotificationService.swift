import ColmenisPushKit
import Foundation
import Intents
import Security
import UserNotifications

final class NotificationService: UNNotificationServiceExtension {
  private var handoff: ColmenisNotificationHandoff<UNNotificationContent>?
  private var resolvedScope: ColmenisNotificationCacheScope?
  private var bestAttemptContent: UNMutableNotificationContent?
  private var restrictedFallbackContent: UNMutableNotificationContent?
  private lazy var interactionCleanup = ColmenisInteractionCleanupRetry(
    containerURL: ageRestrictionContainerURL, deletion: interactionDeletionDeadline)
  private let communicationPresenter = ColmenisCommunicationNotificationPresenter()
  private let interactionDeletionDeadline = ColmenisInteractionDeletionDeadline(
    timeout: 5,
    deleteAllInteractions: { completion in
      INInteraction.deleteAll(completion: completion)
    },
    scheduleTimeout: { delay, action in
      DispatchQueue.global(qos: .utility).asyncAfter(
        deadline: .now() + delay,
        execute: action
      )
    }
  )
  private lazy var appGroupIdentifier =
    Bundle.main.object(
      forInfoDictionaryKey: "ColmenisAppGroupIdentifier"
    ) as? String
  // A session per notification keeps a long-lived extension process from reusing
  // connections that went stale when the network path changed (for example a VPN
  // coming up or dropping).
  private var session: URLSession?
  private var resolver: ColmenisPushNotificationResolving?
  private func makeResolver(session: URLSession) -> ColmenisPushNotificationResolving {
    let keychainAccessGroup =
      Bundle.main.object(
        forInfoDictionaryKey: "ColmenisKeychainAccessGroup"
      ) as? String
    return ColmenisPushNotificationResolver(
      session: session,
      loadCommunitiesData: { [self] in
        Self.loadPushSnapshotData(appGroupIdentifier: self.appGroupIdentifier)
      },
      loadPrivateKey: { communityID in
        Self.loadPrivateKey(
          communityID: communityID,
          keychainAccessGroup: keychainAccessGroup
        )
      },
      notificationCache: notificationCache,
      avatarLoader: notificationAvatarLoader,
      assertionIssuer: Self.assertionIssuer
    )
  }

  /// Process-wide, so consecutive notifications reuse an assertion until it nears expiry.
  private static let assertionIssuer: ColmenisRelayAssertionIssuer = {
    let keychainAccessGroup =
      Bundle.main.object(forInfoDictionaryKey: "ColmenisKeychainAccessGroup") as? String
    return ColmenisRelayAssertionIssuer(
      session: URLSession(configuration: .ephemeral),
      loadSession: {
        loadSharedSession(
          account: ColmenisOrganizationSession.keychainAccount,
          keychainAccessGroup: keychainAccessGroup)
      },
      loadHostedSession: {
        loadSharedSession(
          account: ColmenisOrganizationSession.hostedKeychainAccount,
          keychainAccessGroup: keychainAccessGroup)
      }
    )
  }()

  /// An account session the app shares for NIP-FI assertion issuance.
  private static func loadSharedSession(
    account: String, keychainAccessGroup: String?
  ) -> ColmenisOrganizationSession? {
    var query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: ColmenisOrganizationSession.keychainService,
      kSecAttrAccount as String: account,
      kSecReturnData as String: true,
      kSecMatchLimit as String: kSecMatchLimitOne,
    ]
    if let keychainAccessGroup, !keychainAccessGroup.isEmpty {
      query[kSecAttrAccessGroup as String] = keychainAccessGroup
    }
    var item: CFTypeRef?
    guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
      let data = item as? Data
    else { return nil }
    return try? JSONDecoder().decode(ColmenisOrganizationSession.self, from: data)
  }

  private var notificationCacheRoot: URL? {
    FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
      .appendingPathComponent("notification-enrichment-v1", isDirectory: true)
  }

  private lazy var notificationCache: ColmenisNotificationCache? = {
    guard let directory = notificationCacheRoot else { return nil }
    let cache = ColmenisNotificationCache(directory: directory, isCurrent: { [weak self] scope in
      self?.isCurrent(scope) == true
    })
    let scopes = Self.communities(appGroupIdentifier: appGroupIdentifier)
      .compactMap(ColmenisNotificationCacheScope.init(community:))
    do { try cache.removeRevokedScopes(keeping: scopes) }
    catch { NSLog("Notification cache cleanup failed: %@", String(describing: error)) }
    return cache
  }()

  private lazy var notificationAvatarLoader: ColmenisNotificationAvatarLoader? = {
    guard let directory = notificationCacheRoot else { return nil }
    let accessGroup = Bundle.main.object(forInfoDictionaryKey: "ColmenisKeychainAccessGroup") as? String
    return ColmenisNotificationAvatarLoader(directory: directory,
      privateKey: { Self.loadPrivateKey(communityID: $0, keychainAccessGroup: accessGroup) },
      isCurrent: { [weak self] in self?.isCurrent($0) == true },
      assertionIssuer: Self.assertionIssuer)
  }()

  private func isCurrent(_ scope: ColmenisNotificationCacheScope) -> Bool {
    let accessGroup = Bundle.main.object(forInfoDictionaryKey: "ColmenisKeychainAccessGroup") as? String
    return Self.communities(appGroupIdentifier: appGroupIdentifier).contains {
      ColmenisNotificationCacheScope(community: $0) == scope
    } && scope.matchesAccountKey(
      Self.loadPrivateKey(communityID: scope.communityID, keychainAccessGroup: accessGroup))
  }

  private static func communities(appGroupIdentifier: String?) -> [PushLeaseCommunity] {
    guard let data = loadPushSnapshotData(appGroupIdentifier: appGroupIdentifier),
      let snapshot = try? JSONDecoder().decode(PushLeaseSnapshot.self, from: data)
    else { return [] }
    return snapshot.communities
  }

  override func didReceive(
    _ request: UNNotificationRequest,
    withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void
  ) {
    resolvedScope = nil
    handoff = ColmenisNotificationHandoff(handler: contentHandler)
    guard let content = request.content.mutableCopy() as? UNMutableNotificationContent else {
      finish(request.content)
      return
    }
    // Workaround until upstream PR #8431 lands.
    if content.sound == nil { content.sound = .default }
    // Shown if the relay can't be reached in time. The gateway's fixed body is meant
    // to be replaced and reads like an instruction to the user.
    content.body = String(localized: "You have a new message.")
    restrictedFallbackContent = Self.restrictedFallback(from: content)
    bestAttemptContent = content
    var cleanUserInfo = content.userInfo
    cleanUserInfo.removeValue(forKey: ColmenisPushNavigationTarget.userInfoKey)
    content.userInfo = cleanUserInfo

    let session = URLSession(configuration: .ephemeral)
    self.session = session
    let resolver = makeResolver(session: session)
    self.resolver = resolver
    resolver.resolve { [weak self] resolution in
      guard let self else { return }
      if let resolution {
        guard let scope = resolution.notificationScope, self.isCurrent(scope),
          self.resolver?.isStillAuthorized() == true
        else {
          self.finish(Self.restrictedFallback(from: content))
          return
        }
        self.resolvedScope = scope
        content.title = resolution.title
        content.body = resolution.body
        if let subtitle = resolution.subtitle {
          content.subtitle = subtitle
        }
        if let threadIdentifier = resolution.threadIdentifier {
          content.threadIdentifier = threadIdentifier
        }
        if let navigationTarget = resolution.navigationTarget {
          var userInfo = content.userInfo
          userInfo[ColmenisPushNavigationTarget.userInfoKey] = navigationTarget.userInfoValue
          content.userInfo = userInfo
        }
        self.bestAttemptContent = content
        // finish re-checks scope, authorization and age restriction.
        self.finish(
          self.communicationPresenter.present(ordinaryContent: content, resolution: resolution))
        return
      }
      self.finish(content)
    }
  }

  override func serviceExtensionTimeWillExpire() {
    if let bestAttemptContent {
      finish(bestAttemptContent)
    }
  }

  private func finish(_ content: UNNotificationContent) {
    // Cancelling on expiry also stops a retry that is running or about to start.
    resolver?.cancel()
    session?.invalidateAndCancel()
    session = nil
    handoff?.finish(
      resolvedScope.map { isCurrent($0) && resolver?.isStillAuthorized() != false } == false
        ? Self.restrictedFallback(from: content) : content,
      restrictedFallback: restrictedFallbackContent ?? Self.restrictedFallback(from: content),
      handoffIfAllowed: { deliver in
        ColmenisAgeRestrictionSession.handoffIfAllowed(
          containerURL: ageRestrictionContainerURL, deliver: deliver)
      }
    ) { [self] in
      // The service deadline cannot wait for Intents cleanup. The safe content
      // has already been handed back synchronously, including on expiration.
      let center = UNUserNotificationCenter.current()
      center.removeAllDeliveredNotifications()
      center.removeAllPendingNotificationRequests()
      interactionCleanup.request { error in
        if error != nil { NSLog("Notification cleanup failed; age access is unchanged.") }
        center.removeAllDeliveredNotifications()
        center.removeAllPendingNotificationRequests()
      }
    }
  }

  private var ageRestrictionContainerURL: URL? {
    appGroupIdentifier.flatMap {
      FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0)
    }
  }

  private static func restrictedFallback(
    from content: UNNotificationContent
  ) -> UNMutableNotificationContent {
    let fallback =
      (content.mutableCopy() as? UNMutableNotificationContent)
      ?? UNMutableNotificationContent()
    fallback.title = "Colmenis"
    fallback.subtitle = ""
    fallback.body = String(localized: "Open Colmenis to view this message.")
    fallback.threadIdentifier = ""
    var userInfo = fallback.userInfo
    userInfo.removeValue(forKey: ColmenisPushNavigationTarget.userInfoKey)
    fallback.userInfo = userInfo
    return fallback
  }

  private static func loadPrivateKey(
    communityID: String,
    keychainAccessGroup: String?
  ) -> String? {
    var query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: "colmenis.push.nse.signing",
      kSecAttrAccount as String: communityID,
      kSecReturnData as String: true,
      kSecMatchLimit as String: kSecMatchLimitOne,
    ]
    if let keychainAccessGroup, !keychainAccessGroup.isEmpty {
      query[kSecAttrAccessGroup as String] = keychainAccessGroup
    }
    var item: CFTypeRef?
    guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
      let data = item as? Data
    else { return nil }
    return String(data: data, encoding: .utf8)
  }

  private static func loadPushSnapshotData(appGroupIdentifier: String?) -> Data? {
    loadAppGroupData(
      fileName: ColmenisPushPresentationCacheStore.fileName,
      appGroupIdentifier: appGroupIdentifier,
      maximumBytes: ColmenisPushPresentationCacheStore.maximumSnapshotBytes
    )
  }

  private static func loadAppGroupData(
    fileName: String,
    appGroupIdentifier: String?,
    maximumBytes: Int? = nil
  ) -> Data? {
    guard let appGroupIdentifier,
      let container = FileManager.default.containerURL(
        forSecurityApplicationGroupIdentifier: appGroupIdentifier
      )
    else { return nil }
    let fileURL = container.appendingPathComponent(fileName)
    if let maximumBytes {
      guard let values = try? fileURL.resourceValues(forKeys: [.fileSizeKey]),
        let fileSize = values.fileSize,
        fileSize <= maximumBytes
      else { return nil }
    }
    return try? Data(contentsOf: fileURL)
  }
}
