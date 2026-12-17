import Foundation
import Testing
@testable import LauschLoungeKit

@Suite("Eltern-PIN")
struct ParentPinTests {
    @Test func onlyFourToEightDigitsCount() {
        #expect(ParentPin.isValid("1234"))
        #expect(ParentPin.isValid("12345678"))
        #expect(ParentPin.isValid("123") == false)
        #expect(ParentPin.isValid("123456789") == false)
        #expect(ParentPin.isValid("12a4") == false)
        #expect(ParentPin.isValid("١٢٣٤") == false)
        #expect(ParentPin.make("12") == nil)
    }

    @Test func rightCodeOpensWrongDoesNot() throws {
        let pin = try #require(ParentPin.make("4711", salt: Data([1, 2, 3])))
        #expect(pin.matches("4711"))
        #expect(pin.matches("4712") == false)
        #expect(pin.matches("47110") == false)
        #expect(pin.matches("") == false)
    }

    @Test func storedFormComesBackAndKeepsNoPlainCode() throws {
        let pin = try #require(ParentPin.make("2580"))
        #expect(pin.stored.contains("2580") == false)
        let back = try #require(ParentPin(stored: pin.stored))
        #expect(back == pin)
        #expect(back.matches("2580"))
        #expect(ParentPin(stored: "kaputt") == nil)
        #expect(ParentPin(stored: ":") == nil)
    }

    @Test func sameCodeWithOtherSaltGivesOtherDigest() throws {
        let a = try #require(ParentPin.make("1234", salt: Data([1])))
        let b = try #require(ParentPin.make("1234", salt: Data([2])))
        #expect(a.digest != b.digest)
    }

    @Test func fiveWrongCodesPauseTheMinute() {
        let start = Date(timeIntervalSince1970: 1_000)
        var attempts = PinAttempts()
        for _ in 1..<PinAttempts.allowed { attempts.failed(at: start) }
        #expect(attempts.isLocked(at: start) == false)
        attempts.failed(at: start)
        #expect(attempts.isLocked(at: start.addingTimeInterval(59)))
        #expect(attempts.isLocked(at: start.addingTimeInterval(60)) == false)
        attempts.failed(at: start.addingTimeInterval(61))
        #expect(attempts.failures == 1)
        attempts.succeeded()
        #expect(attempts.failures == 0)
        #expect(attempts.lockedUntil == nil)
    }

    @Test func ownCodeIsAlwaysAskedDeviceOnlyWhereAllowed() {
        #expect(UnlockPlan.make(pinSet: true, deviceAllowed: true, deviceAvailable: true, passcodeSet: true) == UnlockPlan(pin: true, device: true))
        #expect(UnlockPlan.make(pinSet: true, deviceAllowed: false, deviceAvailable: true, passcodeSet: true) == UnlockPlan(pin: true, device: false))
        // Ohne Gerätecode schützt der eigene PIN trotzdem.
        #expect(UnlockPlan.make(pinSet: true, deviceAllowed: true, deviceAvailable: false, passcodeSet: false) == UnlockPlan(pin: true, device: false))
    }

    @Test func withoutOwnCodeTheDeviceDecidesAsBefore() {
        #expect(UnlockPlan.make(pinSet: false, deviceAllowed: true, deviceAvailable: true, passcodeSet: true) == UnlockPlan(pin: false, device: true))
        #expect(UnlockPlan.make(pinSet: false, deviceAllowed: true, deviceAvailable: false, passcodeSet: false) == .open)
        #expect(UnlockPlan.make(pinSet: false, deviceAllowed: true, deviceAvailable: false, passcodeSet: true) == .refuse)
        // Ohne PIN lässt sich das Gerät nicht abschalten, sonst wäre gar nichts geschützt.
        #expect(UnlockPlan.make(pinSet: false, deviceAllowed: false, deviceAvailable: true, passcodeSet: true) == UnlockPlan(pin: false, device: true))
    }

    @Test func storedFormKeepsTheLengthAndOldFormStillReads() throws {
        let pin = try #require(ParentPin.make("123456", salt: Data([4])))
        #expect(pin.length == 6)
        #expect(try #require(ParentPin(stored: pin.stored)).length == 6)
        let old = try #require(ParentPin(stored: "\(pin.salt.base64EncodedString()):\(pin.digest.base64EncodedString())"))
        #expect(old.length == nil)
        #expect(old.matches("123456"))
        #expect(old.learning("123456").length == 6)
        #expect(old.learning("1234").length == nil)
        #expect(ParentPin(stored: "\(pin.salt.base64EncodedString()):\(pin.digest.base64EncodedString()):12") == nil)
    }

    // Ohne Prüfung jeder vollen Eingabe ließen sich alle Codes ungezählt durchtippen.
    @Test func wrongCodeOfFullLengthCountsWithoutConfirming() throws {
        let pin = try #require(ParentPin.make("4711"))
        #expect(PinEntry.judge("1234", before: "123", pin: pin) == .reject)
        #expect(PinEntry.judge("123", before: "12", pin: pin) == .wait)
        #expect(PinEntry.judge("4711", before: "471", pin: pin) == .accept)
        #expect(PinEntry.judge("", before: "1234", pin: pin) == .wait)
        #expect(PinEntry.judge("1234", before: "", pin: nil) == .wait)
    }

    @Test func codeOfUnknownLengthCountsWhenWrongDigitsAreDeleted() throws {
        let made = try #require(ParentPin.make("246810", salt: Data([9])))
        let pin = try #require(ParentPin(stored: "\(made.salt.base64EncodedString()):\(made.digest.base64EncodedString())"))
        // Eltern tippen ihren langen Code durch, ohne dass die kürzeren Stände zählen.
        #expect(PinEntry.judge("2468", before: "246", pin: pin) == .wait)
        #expect(PinEntry.judge("24681", before: "2468", pin: pin) == .wait)
        #expect(PinEntry.judge("246810", before: "24681", pin: pin) == .accept)
        // Wer vier falsche Ziffern wieder löscht, hat einen Versuch verbraucht.
        #expect(PinEntry.judge("123", before: "1234", pin: pin) == .reject)
        #expect(PinEntry.judge("12", before: "123", pin: pin) == .wait)
        #expect(PinEntry.judge("12345678", before: "1234567", pin: pin) == .reject)
    }

    @Test func pausesGrowFromOneMinuteToAnHour() {
        let start = Date(timeIntervalSince1970: 1_000)
        var attempts = PinAttempts()
        var now = start
        for pause in [60.0, 300, 900, 3600, 3600] {
            for _ in 0..<PinAttempts.allowed { attempts.failed(at: now) }
            #expect(attempts.isLocked(at: now.addingTimeInterval(pause - 1)))
            #expect(attempts.isLocked(at: now.addingTimeInterval(pause)) == false)
            now = now.addingTimeInterval(pause)
        }
        attempts.succeeded()
        for _ in 0..<PinAttempts.allowed { attempts.failed(at: now) }
        #expect(attempts.isLocked(at: now.addingTimeInterval(61)) == false)
    }

    // Wegwischen der App darf die Sperre nicht aufheben.
    @Test func attemptsSurviveARestart() throws {
        let start = Date(timeIntervalSince1970: 5_000)
        var attempts = PinAttempts()
        for _ in 0..<PinAttempts.allowed { attempts.failed(at: start) }
        attempts.failed(at: start.addingTimeInterval(120))
        let back = try #require(PinAttempts(stored: attempts.stored))
        #expect(back == attempts)
        #expect(back.isLocked(at: start.addingTimeInterval(30)))
        #expect(back.failures == 1)
        #expect(PinAttempts(stored: "kaputt") == nil)
        #expect(PinAttempts(stored: PinAttempts().stored) == PinAttempts())
    }
}
