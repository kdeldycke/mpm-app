import MPMKit
import Testing

struct PathResolverTests {
    @Test func mergedPATHPreservesLoginOrderFirst() {
        let merged = PathResolver.mergedPATH(
            loginPATH: "/login/first:/login/second",
            processPATH: "/process/only"
        )
        let directories = merged.split(separator: ":").map(String.init)

        #expect(Array(directories.prefix(2)) == ["/login/first", "/login/second"])
        #expect(directories.contains("/process/only"))
    }

    @Test func mergedPATHDeduplicates() {
        let merged = PathResolver.mergedPATH(
            loginPATH: "/a:/b:/a:/opt/homebrew/bin",
            processPATH: "/b:/a"
        )
        let directories = merged.split(separator: ":").map(String.init)

        #expect(directories.filter { $0 == "/a" }.count == 1)
        #expect(directories.filter { $0 == "/b" }.count == 1)
        #expect(directories.filter { $0 == "/opt/homebrew/bin" }.count == 1)
    }

    @Test func mergedPATHAlwaysIncludesFallbacks() {
        let merged = PathResolver.mergedPATH(loginPATH: nil, processPATH: nil)
        let directories = Set(merged.split(separator: ":").map(String.init))

        #expect(directories.contains("/opt/homebrew/bin"))
        #expect(directories.contains("/usr/local/bin"))
        #expect(directories.contains("/usr/bin"))
    }

    @Test func mergedPATHSkipsEmptyComponents() {
        let merged = PathResolver.mergedPATH(loginPATH: "::/a::", processPATH: nil)

        #expect(!merged.contains("::"))
        #expect(!merged.hasPrefix(":"))
        #expect(!merged.hasSuffix(":"))
    }
}
