import Foundation
import Testing
@testable import LampionKit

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
}
