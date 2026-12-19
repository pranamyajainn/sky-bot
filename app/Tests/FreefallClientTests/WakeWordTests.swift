import Foundation
import Testing
@testable import FreefallClient

@Suite struct WakePhraseTests {
    @Test func findsTheNameHoweverItIsWritten() {
        #expect(WakePhrase.command(in: "Hey Skybot open my calendar") == "open my calendar")
        #expect(WakePhrase.command(in: "hey sky bot, open Safari.") == "open Safari")
        #expect(WakePhrase.command(in: "Sky-bot: scroll down") == "scroll down")
        #expect(WakePhrase.command(in: "Hey Skype bot what's on screen?") == "what's on screen")
        #expect(WakePhrase.command(in: "SKYBOT") == "")
    }

    @Test func ignoresSpeechWithoutTheName() {
        #expect(WakePhrase.command(in: "open my calendar") == nil)
        #expect(WakePhrase.command(in: "the sky is blue and the robot is red") == nil)
        #expect(WakePhrase.command(in: "skyboat ride") == nil)
        #expect(WakePhrase.command(in: "") == nil)
    }

    @Test func usesTheWordsAfterTheLastName() {
        #expect(WakePhrase.command(in: "Skybot no wait Skybot close the tab") == "close the tab")
    }

    @Test func stopWordsOnlyStop() {
        #expect(WakePhrase.isStop("stop"))
        #expect(WakePhrase.isStop("Stop it."))
        #expect(WakePhrase.isStop("never mind"))
        #expect(!WakePhrase.isStop("stop the music in Spotify"))
        #expect(!WakePhrase.isStop("open Safari"))
    }
}

@Suite struct WakeTrackerTests {
    @Test func aRequestIsSentOnceTheSpeakerPauses() {
        var t = WakeTracker()
        #expect(t.transcript("Hey", now: 0) == .none)
        #expect(t.transcript("Hey Skybot", now: 0.5) == .heard)
        #expect(t.transcript("Hey Skybot open", now: 1.0) == .none)
        #expect(t.transcript("Hey Skybot open my calendar", now: 1.5) == .none)
        #expect(t.tick(now: 2.0) == .none)  // still inside the pause
        #expect(t.tick(now: 3.0) == .command("open my calendar"))
        #expect(t.tick(now: 4.0) == .none)  // sent once
        #expect(!t.heard)
    }

    @Test func aFinalResultSendsAtOnce() {
        var t = WakeTracker()
        #expect(t.transcript("Skybot scroll", now: 0) == .heard)
        #expect(t.final("Skybot scroll down", now: 0.2) == .command("scroll down"))
    }

    @Test func theNameAloneWaitsThenGivesUp() {
        var t = WakeTracker()
        #expect(t.transcript("Hey Skybot", now: 0) == .heard)
        #expect(t.tick(now: 5) == .none)
        #expect(t.tick(now: 8) == .gaveUp)
        #expect(!t.heard)
    }

    @Test func aPauseAfterTheNameKeepsTheRequest() {
        // The recognizer ended its run after "Hey Skybot"; the next run has no name in it.
        var t = WakeTracker()
        #expect(t.final("Hey Skybot", now: 0) == .heard)
        #expect(t.transcript("open Safari", now: 1.0) == .none)
        #expect(t.tick(now: 2.5) == .command("open Safari"))
    }

    @Test func speechWithoutTheNameIsIgnored() {
        var t = WakeTracker()
        #expect(t.transcript("open my calendar", now: 0) == .none)
        #expect(t.final("open my calendar", now: 1) == .none)
        #expect(t.tick(now: 10) == .none)
    }
}
