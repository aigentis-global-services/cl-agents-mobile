import Flutter
import UIKit
import XCTest
@testable import Colmenis

final class BrowserAuthBridgeTests: XCTestCase {
  @MainActor
  func testInviteHandoffWaitsForActivationAndCancelledAttemptCannotReopen() {
    let messenger = BrowserAuthTestMessenger()
    var active = false
    var starts = 0
    let bridge = ColmenisBrowserAuthBridge(messenger: messenger, isActive: { active },
      startSession: { _ in starts += 1; return true })
    defer { withExtendedLifetime(bridge) {} }
    let arguments = ["url": "https://builderlab.colmenis.ai/api/goose/v1/auth/login"]
    var results: [String] = []
    messenger.invoke("start", arguments: arguments) {
      results.append(($0 as? FlutterError)?.code ?? "success")
    }
    XCTAssertEqual(starts, 0, "An incoming invite must not present auth while inactive")
    XCTAssertTrue(results.isEmpty)
    messenger.invoke("cancel", arguments: [:]) { _ in }
    XCTAssertEqual(results, ["cancelled"])
    active = true
    NotificationCenter.default.post(name: UIApplication.didBecomeActiveNotification, object: nil)
    XCTAssertEqual(starts, 0, "Cancelled handoffs must not reopen sign-in")

    active = false
    messenger.invoke("start", arguments: arguments) {
      results.append(($0 as? FlutterError)?.code ?? "success")
    }
    XCTAssertEqual(starts, 0)
    active = true
    NotificationCenter.default.post(name: UIApplication.didBecomeActiveNotification, object: nil)
    XCTAssertEqual(starts, 1, "Activation must present the original request without a retry")
    NotificationCenter.default.post(name: UIApplication.didBecomeActiveNotification, object: nil)
    XCTAssertEqual(starts, 1)
    XCTAssertEqual(results, ["cancelled"])
    messenger.invoke("cancel", arguments: [:]) { _ in }
    XCTAssertEqual(results, ["cancelled", "cancelled"])
    messenger.invoke("start", arguments: arguments) { _ in }
    XCTAssertEqual(starts, 2, "Ordinary active-app login should start immediately")
    messenger.invoke("cancel", arguments: [:]) { _ in }
  }

  func testAllowsOnlyColmenisBuilderlabLoginPages() {
    var allowedURLs = [
      "https://builderlab.colmenis.ai/api/goose/v1/auth/login?type=cli",
      "https://builderlab.colmenis.ai/api/goose/v1/auth/login",
    ]
    #if DEBUG
    allowedURLs.append("https://builderlab.dev.colmenis.ai/api/goose/v1/auth/login?type=cli")
    allowedURLs.append("https://builderlab.colmenis.localhost/api/goose/v1/auth/login")
    #endif
    for allowed in allowedURLs {
      XCTAssertTrue(ColmenisBrowserAuthBridge.allowsLogin(URL(string: allowed)!), allowed)
    }
    var refusedURLs = [
      "http://builderlab.colmenis.ai/api/goose/v1/auth/login",
      "https://colmenis.ai/api/goose/v1/auth/login",
      "https://sso.colmenis.ai/api/goose/v1/auth/login",
      "https://evilbuilderlab.colmenis.ai/api/goose/v1/auth/login",
      "https://builderlab.colmenis.ai.example.com/api/goose/v1/auth/login",
      "https://builderlab.colmenis.ai/api/goose/v1/auth/me",
      "https://builderlab.colmenis.ai/auth/native",
      "https://a.builderlab.colmenis.ai/api/goose/v1/auth/login",
      "https://builderlab.colmenis.ai:8443/api/goose/v1/auth/login",
      "https://user@builderlab.colmenis.ai/api/goose/v1/auth/login",
      "https://builderlab.colmenis.ai/api/goose/v1/auth/login#fragment",
      "https://app.builderlab.xyz/auth/native",
      "https://block.builderlab.xyz/api/goose/v1/auth/login",
    ]
    #if !DEBUG
    refusedURLs.append("https://builderlab.dev.colmenis.ai/api/goose/v1/auth/login")
    refusedURLs.append("https://builderlab.colmenis.localhost/api/goose/v1/auth/login")
    #endif
    for refused in refusedURLs {
      XCTAssertFalse(ColmenisBrowserAuthBridge.allowsLogin(URL(string: refused)!), refused)
    }
  }
}

private final class BrowserAuthTestMessenger: NSObject, FlutterBinaryMessenger {
  private var handler: FlutterBinaryMessageHandler?
  func send(onChannel channel: String, message: Data?) {}
  func send(onChannel channel: String, message: Data?, binaryReply callback: FlutterBinaryReply?) {
    callback?(nil)
  }
  func setMessageHandlerOnChannel(_ channel: String,
    binaryMessageHandler handler: FlutterBinaryMessageHandler?) -> FlutterBinaryMessengerConnection {
    self.handler = handler
    return 1
  }
  func cleanUpConnection(_ connection: FlutterBinaryMessengerConnection) { handler = nil }
  func invoke(_ method: String, arguments: [String: String], reply: @escaping (Any?) -> Void) {
    let codec = FlutterStandardMethodCodec.sharedInstance()
    handler?(codec.encode(FlutterMethodCall(methodName: method, arguments: arguments))) {
      reply($0.flatMap { codec.decodeEnvelope($0) })
    }
  }
}
