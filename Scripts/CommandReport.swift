// zsh Scripts/command-report.sh [file]
// Summarises Sally's local timing log. The log holds no spoken text, names or targets.
import Foundation

@main enum CommandReport {
    static func main() {
        let url = CommandLine.arguments.dropFirst().first.map { URL(fileURLWithPath: $0) } ?? CommandLog.defaultURL
        print(CommandLog.summary(CommandLog.load(from: url)))
    }
}
