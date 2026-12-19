import Foundation
import Testing

@testable import ColmenisPushKit

@Test func `Round-trip opaque navigation target through notification user info`() {
  let target = ColmenisPushNavigationTarget(
    eventID: "MESSAGE-ID",
    communityID: "community-id",
    channelID: "CHANNEL/GENERAL"
  )

  #expect(
    ColmenisPushNavigationTarget.decodeIfPresent(
      from: [ColmenisPushNavigationTarget.userInfoKey: target.userInfoValue]
    ) == target
  )
  #expect(target.eventID == "MESSAGE-ID")
  #expect(target.channelID == "CHANNEL/GENERAL")
}

@Test func `Reject incomplete or malformed navigation target`() {
  #expect(
    ColmenisPushNavigationTarget.decodeIfPresent(
      from: [
        ColmenisPushNavigationTarget.userInfoKey: [
          "event_id": "message-id",
          "community_id": "community-id",
        ]
      ]
    ) == nil
  )

  #expect(
    ColmenisPushNavigationTarget.decodeIfPresent(
      from: [
        ColmenisPushNavigationTarget.userInfoKey: [
          "event_id": "",
          "community_id": "community-id",
          "channel_id": "channel-id",
        ]
      ]
    ) == nil
  )

  #expect(
    ColmenisPushNavigationTarget.decodeIfPresent(
      from: [
        ColmenisPushNavigationTarget.userInfoKey: [
          "event_id": "message-id",
          "community_id": "community-id",
          "channel_id": "",
        ]
      ]
    ) == nil
  )
}

@Test func `Buffer preserves cold-start target until consumed`() {
  let first = ColmenisPushNavigationTarget(
    eventID: String(repeating: "a", count: 64),
    communityID: "community-id",
    channelID: "123e4567-e89b-42d3-a456-426614174000"
  )
  let second = ColmenisPushNavigationTarget(
    eventID: String(repeating: "b", count: 64),
    communityID: "community-id",
    channelID: "123e4567-e89b-42d3-a456-426614174000"
  )
  let buffer = ColmenisPushNavigationBuffer()

  buffer.record(first)
  buffer.remove(ifMatching: second)
  #expect(buffer.peek() == first)
  #expect(buffer.take() == first)
  #expect(buffer.take() == nil)
}

@Test func `Reply target preserves containing thread through user info and cold-start buffer`() {
  let target = ColmenisPushNavigationTarget(
    eventID: "reply", communityID: "community", channelID: "channel", threadRootID: "parent"
  )
  let decoded = ColmenisPushNavigationTarget.decodeIfPresent(
    from: [ColmenisPushNavigationTarget.userInfoKey: target.userInfoValue]
  )
  #expect(decoded == target)
  let buffer = ColmenisPushNavigationBuffer()
  buffer.record(target)
  #expect(buffer.take() == target)
}

@Test func `Reject malformed optional thread and unknown navigation fields`() {
  let cases: [[String: Any]] = [
    ["thread_root_id": ""], ["thread_root_id": 42], ["unknown": "value"],
  ]
  for extra in cases {
    var raw: [String: Any] = [
      "event_id": "reply", "community_id": "community", "channel_id": "channel",
    ]
    raw.merge(extra) { _, new in new }
    #expect(ColmenisPushNavigationTarget.decodeIfPresent(
      from: [ColmenisPushNavigationTarget.userInfoKey: raw]
    ) == nil)
  }
}

@Test func `Empty reply marker preserves channel navigation`() {
  let thread = ColmenisPushNavigationTarget.threadRootID(in: [["e", "", "", "reply"]])
  #expect(thread == nil)
  let target = ColmenisPushNavigationTarget(
    eventID: "message", communityID: "community", channelID: "channel", threadRootID: thread
  )
  #expect(ColmenisPushNavigationTarget.decodeIfPresent(
    from: [ColmenisPushNavigationTarget.userInfoKey: target.userInfoValue]
  ) == target)
}

@Test func `Thread destination keeps direct parent and broadcast semantics`() {
  let parent = String(repeating: "a", count: 64)
  let tags = [["e", "outer-root", "", "root"], ["e", parent, "", "reply"]]
  #expect(ColmenisPushNavigationTarget.threadRootID(in: tags) == parent)
  #expect(ColmenisPushNavigationTarget.threadRootID(in: tags + [["broadcast", "1"]]) == nil)
  #expect(ColmenisPushNavigationTarget.threadRootID(in: [["e", "outer-root", "", "root"]]) == nil)
}

@Test func `Last valid reply marker wins despite trailing malformed markers`() {
  let first = String(repeating: "a", count: 64)
  let last = String(repeating: "B", count: 64)
  let invalidIDs = ["", "bad", String(repeating: "a", count: 63),
    String(repeating: "a", count: 65), String(repeating: "g", count: 64),
    String(repeating: "é", count: 64)]
  for invalid in invalidIDs {
    let invalidTag = ["e", invalid, "", "reply"]
    #expect(ColmenisPushNavigationTarget.threadRootID(in: [invalidTag]) == nil)
    #expect(ColmenisPushNavigationTarget.threadRootID(in: [
      ["e", first, "", "reply"], ["e", last, "", "reply"], invalidTag,
    ]) == last.lowercased())
  }
}
