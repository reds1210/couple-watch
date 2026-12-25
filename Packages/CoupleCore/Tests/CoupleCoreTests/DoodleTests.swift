import Foundation
import Testing

@testable import CoupleCore

private func stroke(_ points: [(Int, Int, Milliseconds)], color: Doodle.Color = .cream) -> Doodle.Stroke {
    Doodle.Stroke(color: color, width: 6, points: points.map { Doodle.Point(x: $0.0, y: $0.1, time: $0.2) })
}

@Suite struct DoodleTests {
    @Test func recorderNormalises() throws {
        var recorder = try #require(DoodleRecorder(width: 200, height: 100))
        #expect(recorder.doodle.isEmpty)
        recorder.move(x: 1, y: 1, at: 0)  // The finger is not down.
        recorder.begin(x: 100, y: 50, color: .red, lineWidth: 2, at: 70_000)
        recorder.move(x: 300, y: -20, at: 70_040)
        recorder.end()
        recorder.move(x: 0, y: 0, at: 70_050)
        recorder.begin(x: 0, y: 100, color: .blue, lineWidth: 4, at: 71_000)
        #expect(
            recorder.doodle
                == Doodle(
                    aspectRatio: 2_000,
                    strokes: [
                        Doodle.Stroke(
                            color: .red, width: 10,
                            points: [
                                Doodle.Point(x: 500, y: 500, time: 0), Doodle.Point(x: 1_000, y: 0, time: 40),
                            ]),
                        Doodle.Stroke(color: .blue, width: 20, points: [Doodle.Point(x: 0, y: 1_000, time: 1_000)]),
                    ]))
        #expect(recorder.doodle.duration == 1_000)
        recorder.undo()
        #expect(recorder.doodle.strokes.count == 1)
        recorder.undo()
        #expect(recorder.doodle.isEmpty)
        // After everything was taken back, the time starts again.
        recorder.begin(x: 0, y: 0, color: .cream, lineWidth: 2, at: 90_000)
        #expect(recorder.doodle.strokes.first?.points.first?.time == 0)
    }

    @Test func impossibleCanvas() {
        for (width, height) in [(0.0, 10.0), (10, 0), (-1, 10), (.nan, 10), (10, .infinity)] {
            #expect(DoodleRecorder(width: width, height: height) == nil)
        }
    }

    @Test func toleratesStrangeInput() throws {
        let text = """
            {"ar":838,"new":true,"s":[
              {"c":2,"w":6,"p":[10,20,0,30,40]},
              {"c":77,"w":0,"p":[-5,2000,-1,500.4,500.6,10,1,1,5]},
              {"p":[1,2,3]},
              {"c":"green","w":6,"p":[1,2,3]},
              {"c":1,"w":6,"p":[]},
              {"c":1,"w":6}]}
            """
        let doodle = try WireJSON.decode(Doodle.self, from: Data(text.utf8))
        #expect(
            doodle.strokes == [
                stroke([(10, 20, 0)], color: .blue),
                Doodle.Stroke(
                    color: .cream, width: 1,
                    points: [
                        Doodle.Point(x: 0, y: 1_000, time: 0), Doodle.Point(x: 500, y: 501, time: 10),
                        Doodle.Point(x: 1, y: 1, time: 10),
                    ]),
                stroke([(1, 2, 3)]),
                stroke([(1, 2, 3)]),
            ])
    }

    @Test func evenMovementNeedsOnlyItsEnds() {
        let line = stroke((0...100).map { ($0 * 10, 500, Milliseconds($0) * 16) })
        let result = Doodle(aspectRatio: 1_000, strokes: [line]).simplified()
        #expect(result.strokes[0].points.map(\.x) == [0, 1_000])
        #expect(result.duration == 1_600)
    }

    @Test func aPauseInsideALineSurvives() {
        // Half the way, wait for a second, then the other half.
        var points: [(Int, Int, Milliseconds)] = []
        for step in 0...50 { points.append((step * 10, 500, Milliseconds(step) * 16)) }
        for step in 0...50 { points.append((500 + step * 10, 500, 1_800 + Milliseconds(step) * 16)) }
        let result = Doodle(aspectRatio: 1_000, strokes: [stroke(points)]).simplified()
        let times = result.strokes[0].points.map { $0.time }
        #expect(times == [0, 800, 1_800, 2_600])
    }

    @Test func simplificationIsInvisible() {
        // A spiral with an uneven speed.
        let points = (0...2_000).map { step -> (Int, Int, Milliseconds) in
            let angle = Double(step) / 60
            let radius = Double(step) / 5
            return (
                Int((500 + radius * cos(angle)).rounded()), Int((500 + radius * sin(angle)).rounded()),
                Milliseconds(step * 4 + (step / 300) * 90)
            )
        }
        let original = Doodle(aspectRatio: 1_000, strokes: [stroke(points)])
        let result = original.simplified()
        let kept = result.strokes[0].points
        #expect(kept.count < points.count / 2)
        #expect(kept.first == original.strokes[0].points.first && kept.last == original.strokes[0].points.last)
        var next = 1
        for point in original.strokes[0].points {
            while next < kept.count - 1, kept[next].time < point.time { next += 1 }
            let shown = Doodle.position(at: point.time, from: kept[next - 1], to: kept[next])
            #expect(hypot(shown.x - Double(point.x), shown.y - Double(point.y)) <= 1.001)
        }
    }

    @Test func aLongWildDrawingFitsIntoOneEvent() throws {
        var random = Randomness(seed: 3)
        var time: Milliseconds = 0
        let strokes = (0..<60).map { _ in
            stroke(
                (0..<200).map { _ in
                    time += Milliseconds(random.next(in: 5...30))
                    return (random.next(in: 0...1_000), random.next(in: 0...1_000), time)
                })
        }
        let original = Doodle(aspectRatio: 838, strokes: strokes)
        #expect(original.size > WireLimits.maximumBoxContent)
        let result = original.simplified()
        #expect(result.size <= WireLimits.maximumBoxContent)
        #expect(result.strokes.count == 60)
        // What matters in the end: it can be encrypted and sent.
        let box = try Fixture.keys().seal(CoupleEvent(at: 1_798_214_576_742, body: .doodle(result)), id: "id", from: .a)
        let size = try #require(Base64URL.decode(box)).count
        #expect(size <= WireLimits.maximumBoxSize)
    }

    @Test func tooManyDotsLoseTheLastOnes() {
        let dots = (0..<400).map { stroke([($0, $0, Milliseconds($0) * 100)]) }
        let result = Doodle(aspectRatio: 1_000, strokes: dots).simplified(toFit: 3_000)
        #expect(result.size <= 3_000)
        #expect(result.strokes.count > 40)
        #expect(result.strokes == Array(dots.prefix(result.strokes.count)))
        #expect(Doodle(aspectRatio: 1_000, strokes: dots).simplified(toFit: 10).isEmpty)
    }

    @Test func replayShortensPauses() {
        let doodle = Doodle(
            aspectRatio: 1_000,
            strokes: [
                stroke([(0, 0, 0), (100, 0, 200)]), stroke([(0, 0, 5_200), (100, 0, 5_400)]),
                stroke([(0, 0, 5_500), (100, 0, 5_700)]),
            ])
        let replay = DoodleReplay(doodle, longestPause: 400, longestDuration: 8_000)
        #expect(replay.doodle.strokes.map { $0.points.map(\.time) } == [[0, 200], [600, 800], [900, 1_100]])
        #expect(replay.duration == 1_100)
        // Without a limit nothing changes.
        #expect(DoodleReplay(doodle, longestPause: 10_000, longestDuration: 10_000).doodle == doodle)
    }

    @Test func aLateBeginningCountsAsAPause() {
        let doodle = Doodle(aspectRatio: 1_000, strokes: [stroke([(0, 0, 9_000), (100, 0, 9_100)])])
        let replay = DoodleReplay(doodle, longestPause: 0)
        #expect(replay.doodle.strokes[0].points.map(\.time) == [0, 100])
    }

    @Test func replayIsFasterWhenItWouldTakeTooLong() {
        let doodle = Doodle(aspectRatio: 1_000, strokes: [stroke([(0, 0, 0), (500, 0, 10_000), (1_000, 0, 20_000)])])
        let replay = DoodleReplay(doodle, longestDuration: 5_000)
        #expect(replay.duration == 5_000)
        #expect(replay.doodle.strokes[0].points.map(\.time) == [0, 2_500, 5_000])
    }

    @Test func replayFrames() {
        let doodle = Doodle(
            aspectRatio: 1_000, strokes: [stroke([(0, 0, 0), (100, 50, 100)]), stroke([(7, 7, 300)], color: .red)])
        let replay = DoodleReplay(doodle)
        #expect(replay.strokes(at: -1).isEmpty)
        #expect(replay.strokes(at: 0) == [stroke([(0, 0, 0), (0, 0, 0)])])
        #expect(replay.strokes(at: 50) == [stroke([(0, 0, 0), (50, 25, 50)])])
        #expect(replay.strokes(at: 100) == [doodle.strokes[0]])
        #expect(replay.strokes(at: 300) == doodle.strokes)
        #expect(replay.strokes(at: replay.duration) == doodle.strokes)
        #expect(DoodleReplay(Doodle(aspectRatio: 1_000, strokes: [])).duration == 0)
    }
}
