// Verify the shipping parser and model requests against synthetic input. No actions execute.
import Foundation
import SallyCore

@main struct Check {
    static func main() async throws {
        let router = Glimmer()
        try await router.warmRouter()
        let keys = ["other","newTab","newWindow","nextTab","prevTab","refresh","down","up","find",
                    "addressBar","pageBack","pageForward","zoomIn","zoomOut"]
        let commands: [Action] = [.shortcut("command t"), .shortcut("command n"),
            .shortcut("control tab"), .shortcut("control shift tab"), .shortcut("command r"),
            .scroll("down"), .scroll("up"), .shortcut("command f"), .shortcut("command l"),
            .shortcut("command ["), .shortcut("command ]"), .shortcut("command ="), .shortcut("command -")]
        for path in CommandLine.arguments.dropFirst() {
            let rows = try String(contentsOfFile:path,encoding:.utf8).split(separator:"\n")
            var direct=0, matched=0, wrong=0, outside=0, accepted=0, timeouts=0, times=[Double]()
            for row in rows {
                let pair=row.split(separator:"\t").map(String.init)
                let label=keys.firstIndex(of:pair[0])!
                let text=pair[1]
                if label==0 { outside += 1 }
                if let native=Commands.parseSpeech(text) {
                    if label>0 {
                        let expected: Action = switch pair[0] {
                        case "pageBack": .history(forward: false)
                        case "pageForward": .history(forward: true)
                        default: commands[label-1]
                        }
                        if native == [expected] { direct += 1 }
                        else { print("NATIVE MISMATCH",text,native); wrong += 1 }
                    }
                    continue
                }
                guard let request=BrowserRequest(text) else {continue}
                let start=DispatchTime.now().uptimeNanoseconds
                let action: Action?
                do { action = try await router.route(request) }
                catch let error as URLError where error.code == .timedOut {
                    timeouts += 1
                    action = nil
                }
                times.append(Double(DispatchTime.now().uptimeNanoseconds-start)/1e6)
                guard let action else {continue}
                if label>0 && action==commands[label-1] {matched += 1}
                else {
                    print("MISMATCH",text,action)
                    if label==0 {accepted += 1} else {wrong += 1}
                }
            }
            times.sort()
            print(path, "simple",rows.count-outside,"direct",direct,"verified model",matched,"wrong",wrong,
                  "outside",outside,"model overreach",accepted,"calls",times.count,"timeouts",timeouts)
            if !times.isEmpty { print("warm ms p50",times[times.count/2],"p95", times[Int(Double(times.count)*0.95)]) }
            guard wrong == 0, accepted == 0, matched>0 else { exit(1) }
        }
    }
}
