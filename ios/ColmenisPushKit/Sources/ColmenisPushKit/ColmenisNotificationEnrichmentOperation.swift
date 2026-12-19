import Foundation

/// One notification's presentation deadline, independent of the lifetime of its fetches.
final class ColmenisNotificationEnrichmentOperation {
  enum RefreshResult {
    case profile(VerifiedNostrEvent?)
    case channel(VerifiedNostrEvent?, VerifiedNostrEvent?)
  }
  typealias Refresh = (Bool, Bool, @escaping (RefreshResult) -> Void) -> Void
  private let event: VerifiedNostrEvent
  private let community: PushLeaseCommunity
  private let scope: ColmenisNotificationCacheScope
  private let cache: ColmenisNotificationCache
  typealias LoadAvatar = (
    String, ColmenisNotificationCacheScope, @escaping (Result<Data, Error>) -> Void
  ) -> Void
  typealias ScheduleDeadline = (DispatchQueue, @escaping () -> Void) -> Void
  private let loadAvatar: LoadAvatar?
  private let scheduleDeadline: ScheduleDeadline
  private let now: () -> Date
  private let isCurrent: () -> Bool
  private let refresh: Refresh
  private var completion: ((ColmenisPushResolution?) -> Void)?
  private let queue = DispatchQueue(label: "colmenis.notification.enrichment")
  private let workQueue = DispatchQueue(
    label: "colmenis.notification.enrichment.storage", qos: .utility)
  private var pendingProfile = false
  private var pendingChannel = false
  private var avatarLoading = false
  private var profile: ColmenisNotificationMetadata?
  private var channel: ColmenisNotificationMetadata?
  private var membership: ColmenisNotificationMetadata?
  private var avatar: ColmenisNotificationAvatar?

  init(
    event: VerifiedNostrEvent, community: PushLeaseCommunity, scope: ColmenisNotificationCacheScope,
    cache: ColmenisNotificationCache, avatarLoader: ColmenisNotificationAvatarLoader?,
    now: @escaping () -> Date, isCurrent: @escaping () -> Bool,
    loadAvatar: LoadAvatar? = nil,
    scheduleDeadline: @escaping ScheduleDeadline = { queue, action in
      queue.asyncAfter(deadline: .now() + 1.5, execute: DispatchWorkItem(block: action))
    },
    refresh: @escaping Refresh, completion: @escaping (ColmenisPushResolution?) -> Void
  ) {
    self.event = event
    self.community = community
    self.scope = scope
    self.cache = cache
    self.loadAvatar =
      loadAvatar
      ?? avatarLoader.map { loader in
        { source, scope, completion in
          loader.load(source: source, scope: scope, completion: completion)
        }
      }
    self.scheduleDeadline = scheduleDeadline
    self.now = now
    self.isCurrent = isCurrent
    self.refresh = refresh
    self.completion = completion
  }

  func start() {
    queue.async { [self] in
      scheduleDeadline(queue) { [self] in deliver() }
      readCache { [self] in
        let refreshProfile = profile?.isFresh(at: now()) != true
        let refreshChannel =
          channelID != nil
          && (channel?.isFresh(at: now()) != true || membership?.isFresh(at: now()) != true)
        if refreshProfile || refreshChannel {
          pendingProfile = refreshProfile
          pendingChannel = refreshChannel
          refresh(refreshProfile, refreshChannel) { [self] result in
            workQueue.async { [self] in
              if isCurrent() {
                do {
                  switch result {
                  case .profile(let profile):
                    if let profile { try cache.save(event: profile, scope: scope) }
                  case .channel(let channel, let membership):
                    try cache.saveChannel(channel: channel, membership: membership, scope: scope)
                  }
                } catch { report(error) }
              }
              readCache { [self] in
                switch result {
                case .profile: pendingProfile = false
                case .channel: pendingChannel = false
                }
                if !pendingProfile { fetchAvatar() }
              }
            }
          }
          if !pendingProfile { fetchAvatar() }
        } else {
          fetchAvatar()
        }
      }
    }
  }

  private var channelID: String? {
    ColmenisPushNotificationResolver.tagValue("h", in: event)
  }

  private func readCache(completion: @escaping () -> Void) {
    workQueue.async { [self] in
      var loaded = ColmenisNotificationCache.Presentation()
      do {
        loaded = try cache.presentation(
          scope: scope, sender: event.pubkey,
          channelID: channelID, authority: community.relayMetadataPubkey?.lowercased())
      } catch { report(error) }
      let snapshot = loaded
      queue.async { [self] in
        profile = snapshot.profile
        avatar = snapshot.avatar
        channel = snapshot.channel
        membership = snapshot.membership
        completion()
      }
    }
  }

  private var avatarIsFresh: Bool {
    guard let avatar else { return false }
    let age = now().timeIntervalSince(avatar.savedAt)
    return age >= 0 && age < ColmenisNotificationMetadata.freshness
  }

  private func fetchAvatar() {
    guard !avatarLoading else { return }
    guard isCurrent(), let profile, let source = ColmenisNotificationCache.picture(profile.event),
      avatar?.source != source || !avatarIsFresh, let loadAvatar
    else {
      deliverIfReady()
      return
    }
    avatarLoading = true
    // Decoding and persistence cannot occupy the delivery deadline's queue.
    workQueue.async { [self] in
      let requestID: String
      do {
        guard
          let registered = try cache.beginAvatarRequest(
            profileID: profile.event.id, pubkey: event.pubkey, scope: scope)
        else {
          readCache { [self] in
            avatarLoading = false
            deliverIfReady()
          }
          return
        }
        requestID = registered
      } catch {
        report(error)
        readCache { [self] in
          avatarLoading = false
          deliverIfReady()
        }
        return
      }
      loadAvatar(source, scope) { [self] result in
        workQueue.async { [self] in
          switch result {
          case .success(let data):
            do {
              try cache.saveAvatar(
                data, source: source, profileID: profile.event.id, requestID: requestID,
                pubkey: event.pubkey, scope: scope)
            } catch { report(error) }
          case .failure(let error): report(error)
          }
          readCache { [self] in
            avatarLoading = false
            deliverIfReady()
          }
        }
      }
    }
  }

  private func deliverIfReady() {
    if !pendingProfile && !pendingChannel && !avatarLoading { deliver() }
  }

  private func deliver() {
    guard let completion else { return }
    self.completion = nil
    guard isCurrent() else {
      completion(nil)
      return
    }
    let cachedProfile = profile.map { record in
      let metadata = ColmenisPushPresentationCacheStore.profileMetadata(record.event)
      return ColmenisPushCachedProfile(
        communityID: community.id, relayOrigin: scope.relayOrigin,
        pubkey: event.pubkey, displayName: metadata.displayName,
        pictureHash: metadata.pictureHash, avatarPNG: avatar?.data,
        eventID: record.event.id, eventCreatedAt: record.event.createdAt,
        cachedAt: Int(record.checkedAt.timeIntervalSince1970))
    }
    let cachedChannel = community.relayMetadataPubkey.flatMap {
      ColmenisPushNotificationResolver.ephemeralChannel(
        metadataEvent: channel?.event, membershipEvent: membership?.event, cached: nil,
        communityID: community.id, relayOrigin: scope.relayOrigin, relayMetadataPubkey: $0,
        cachedAt: Int(now().timeIntervalSince1970))
    }
    completion(
      ColmenisPushNotificationResolver.makeResolution(
        event: event, community: community, profile: cachedProfile, channel: cachedChannel))
  }

  private func report(_ error: Error) {
    // These records are a rebuildable cache. Failure is observable, and the
    // next notification retries rather than treating it as an authoritative empty profile.
    NSLog("Notification enrichment failed: %@", String(describing: error))
  }
}
