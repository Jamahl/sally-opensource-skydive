import Foundation
import Testing
@testable import SallyCore

struct VisionRouterTests {
    @Test func uncertainDecisionsUseReasoning() {
        #expect(VisionRoute.needsContext("Click the post underneath Marc"))
        #expect(VisionRoute.choose([:]) == .reasoning)
        #expect(VisionRoute.choose(["choice":"fast","probabilities":["fast":0.76]]) == .reasoning)
        #expect(VisionRoute.choose(["choice":"fast","probabilities":["fast":0.95]]) == .fast)
    }

    @Test func onlyOneValidClick() {
        let call = #"<tool_call>{"name":"computer_use","arguments":{"action":"left_click","coordinate":[335.2,758.3]}}</tool_call>"#
        #expect(VisionRoute.fast.point(call)?.y == 758.3 / 1000)
        #expect(VisionRoute.fast.point(call + call) == nil)
        #expect(VisionRoute.fast.point(call.replacingOccurrences(of:"left_click", with:"type")) == nil)
        #expect(VisionRoute.reasoning.point(#"{"action":"click","x":500,"y":250}"#) == CGPoint(x:0.5,y:0.25))
        #expect(VisionRoute.reasoning.point(#"{"action":"click","x":1500,"y":250}"#) == nil)
        #expect(VisionRoute.reasoning.point(#"{"action":"none","x":0,"y":0}"#) == nil)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["SALLY_ROUTE_BENCH"] == "1"))
    func localReplay() async throws {
        let client = Glimmer()
        try await client.warm()
        try await client.warmVisionRouter()
        let prompts = ["Click Show more","Click the Guardian logo","Click Leaderboards","Click on Help",
                       "Click the article by Satya","Click the rightmost video","Click the second main link",
                       "Click the first article in the newest section"]
        var times = [Double]()
        for i in 0..<40 {
            let command = prompts[i % prompts.count]
            let start = ProcessInfo.processInfo.systemUptime
            let route = try await client.visionRoute(command)
            times.append(1000 * (ProcessInfo.processInfo.systemUptime - start))
            if i < prompts.count { print(command,route) }
        }
        times.sort()
        print("Router ms median",times[20],"p95",times[37],"max",times[39])
        let image = try Data(contentsOf: URL(fileURLWithPath:"work/webmodels/results.png"))
        for route in [VisionRoute.fast, .reasoning] {
            let point = try #require(try await client.locate(prompts[0], image:image, route:route))
            print(route,point)
            #expect(CGRect(x:96,y:510,width:752,height:63).contains(CGPoint(x:point.x*1280,y:point.y*720)))
        }
    }
}
