import XCTest
@testable import AgentBar

final class CodexQuotaTests: XCTestCase {
    func testUsesCodexBucketAndIdentifiesWindowsByDuration() throws {
        let data = Data(#"""
            {
              "rateLimits": {"limitId":"codex","primary":{"usedPercent":100,"windowDurationMins":300}},
              "rateLimitsByLimitId": {
                "codex": {
                  "primary":{"usedPercent":36,"windowDurationMins":10080},
                  "secondary":{"usedPercent":21,"windowDurationMins":300,"resetsAt":1730947200}
                },
                "another_model": {"primary":{"usedPercent":91,"windowDurationMins":300}}
              }
            }
            """#.utf8)
        let quota = try JSONDecoder().decode(CodexQuota.self, from: data)

        XCTAssertEqual(quota.fiveHour?.percentRemaining, 79)
        XCTAssertEqual(quota.fiveHour?.resetDate, Date(timeIntervalSince1970: 1_730_947_200))
        XCTAssertEqual(quota.weekly?.percentRemaining, 64)
    }

    func testReadsWeeklyOnlyFromLegacyServerAndIgnoresNotifications() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let executable = directory.appendingPathComponent("codex")
        let script = #"""
            #!/bin/sh
            set -eu
            test "$1" = "app-server"
            read -r initialize
            case "$initialize" in (*'"method":"initialize"'*) ;; (*) exit 2 ;; esac
            printf '%s\n' '{"id":1,"result":{}}'
            read -r initialized
            read -r quota
            case "$quota" in (*'"method":"account/rateLimits/read"'*) ;; (*) exit 3 ;; esac
            printf '%s\n' '{"method":"account/updated","params":{}}'
            printf '%s\n' '{"id":2,"result":{"rateLimits":{"primary":{"usedPercent":101,"windowDurationMins":10080}}}}'
            """#
        try Data(script.utf8).write(to: executable)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)

        let quota = try CodexQuotaClient.read(using: executable)
        XCTAssertNil(quota.fiveHour)
        XCTAssertEqual(quota.weekly?.percentRemaining, 0)
        XCTAssertNil(quota.weekly?.resetDate)
    }
}
