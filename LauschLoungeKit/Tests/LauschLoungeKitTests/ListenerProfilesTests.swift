import Foundation
import Testing
@testable import LauschLoungeKit

@Suite("Profile")
struct ListenerProfilesTests {
    @Test func startsWithTheOwnerOnly() {
        let registry = ProfileRegistry()
        #expect(registry.profiles.map(\.id) == ["main"])
        #expect(registry.active.isMain)
        #expect(registry.others.isEmpty)
    }

    @Test func childIsAddedAndActivated() {
        var registry = ProfileRegistry()
        let child = registry.add(named: "  Kinder ", isChild: true, id: "k1")
        #expect(child.name == "Kinder")
        #expect(child.isChild)
        registry.activate("k1")
        #expect(registry.active.id == "k1")
        // Unbekannte Profile ändern nichts.
        registry.activate("gibt-es-nicht")
        #expect(registry.active.id == "k1")
    }

    @Test func anotherPersonIsNotLocked() {
        var registry = ProfileRegistry()
        let person = registry.add(named: "Anna", isChild: false, id: "p1")
        #expect(person.isChild == false)
        #expect(registry.others.map(\.id) == ["p1"])
        registry.activate("p1")
        // Aus dem Profil einer anderen Person geht es ohne Entsperren zurück.
        #expect(registry.needsUnlock(toActivate: "main") == false)
    }

    @Test func leavingAChildNeedsTheOwner() {
        var registry = ProfileRegistry()
        registry.add(named: "Kinder", isChild: true, id: "k1")
        registry.add(named: "Ole", isChild: true, id: "k2")
        // Vom eigenen Profil ins Kinderprofil geht es ohne Entsperren.
        #expect(registry.needsUnlock(toActivate: "k1") == false)
        registry.activate("k1")
        #expect(registry.needsUnlock(toActivate: "main") == true)
        #expect(registry.needsUnlock(toActivate: "k2") == true)
        #expect(registry.needsUnlock(toActivate: "k1") == false)
    }

    @Test func theCarNeverLeavesAChildsProfile() {
        var registry = ProfileRegistry()
        registry.add(named: "Kinder", isChild: true, id: "k1")
        registry.add(named: "Anna", isChild: false, id: "p1")
        registry.activate("k1")
        // Im Auto lässt sich weder Code noch Face ID fragen: alle anderen Profile bleiben zu.
        #expect(registry.carChoices.map(\.state) == [.locked, .current, .locked])
        #expect(registry.activateInCar("main") == false)
        #expect(registry.activateInCar("p1") == false)
        #expect(registry.active.id == "k1")
    }

    @Test func theCarSwitchesFreelyOutsideAChildsProfile() {
        var registry = ProfileRegistry()
        registry.add(named: "Kinder", isChild: true, id: "k1")
        registry.add(named: "Anna", isChild: false, id: "p1")
        #expect(registry.carChoices.map(\.state) == [.current, .open, .open])
        #expect(registry.activateInCar("p1") == true)
        #expect(registry.active.id == "p1")
        // Ins Kinderprofil geht es auch im Auto, denn dort wird nichts geöffnet.
        #expect(registry.activateInCar("k1") == true)
        #expect(registry.active.id == "k1")
    }

    @Test func theCarOffersProfilesOnlyWhenThereAreSeveral() {
        var registry = ProfileRegistry()
        #expect(registry.offersCarSwitch == false)
        #expect(registry.activateInCar("main") == false)
        #expect(registry.activateInCar("gibt-es-nicht") == false)
        registry.add(named: "Anna", isChild: false, id: "p1")
        #expect(registry.offersCarSwitch == true)
    }

    @Test func withoutDeviceCodeNobodyIsLockedIn() {
        // Ohne Gerätecode kann iOS niemanden prüfen; das Kinderprofil darf dann keine Falle sein.
        #expect(ProfileRegistry.ownerCheck(available: false, passcodeSet: false) == .skip)
        #expect(ProfileRegistry.ownerCheck(available: true, passcodeSet: true) == .ask)
        // Gesperrte biometrische Prüfung bei gesetztem Code bleibt eine Sperre.
        #expect(ProfileRegistry.ownerCheck(available: false, passcodeSet: true) == .refuse)
    }

    @Test func ownerStaysAndRemovingTheActiveGoesHome() {
        var registry = ProfileRegistry()
        registry.add(named: "Kinder", isChild: true, id: "k1")
        #expect(registry.remove("main") == false)
        registry.activate("k1")
        #expect(registry.remove("k1") == true)
        #expect(registry.active.isMain)
        #expect(registry.remove("k1") == false)
    }

    @Test func kindCanChangeButNotForTheOwner() {
        var registry = ProfileRegistry()
        registry.add(named: "Anna", isChild: false, id: "p1")
        registry.setChild("p1", true)
        #expect(registry.profile("p1")?.isChild == true)
        registry.setChild("main", true)
        #expect(registry.profile("main")?.isChild == false)
    }

    @Test func renameTrims() {
        var registry = ProfileRegistry()
        registry.add(named: "Kinder", isChild: true, id: "k1")
        registry.rename("k1", to: " Mia ")
        #expect(registry.profile("k1")?.name == "Mia")
    }

    // Das eigene Profil bekommt einen Namen und bleibt dabei das eigene.
    @Test func ownerCanBeNamed() {
        var registry = ProfileRegistry()
        registry.rename(ListenerProfile.mainId, to: " Simon ")
        #expect(registry.profile("main")?.name == "Simon")
        #expect(registry.profile("main")?.isMain == true)
        #expect(registry.others.isEmpty)
    }

    @Test func survivesSaving() throws {
        var registry = ProfileRegistry(ownerName: "Simon")
        registry.add(named: "Kinder", isChild: true, id: "k1")
        registry.activate("k1")
        let copy = try JSONDecoder().decode(ProfileRegistry.self, from: JSONEncoder().encode(registry))
        #expect(copy == registry)
    }

    @Test func ownerKeepsTheOldPlaces() {
        let base = URL(filePath: "/daten/Podcasts")
        #expect(ProfileScope.defaultsSuite(for: "main") == nil)
        #expect(ProfileScope.service("de.godsapp.lampion.plex", for: "main") == "de.godsapp.lampion.plex")
        #expect(ProfileScope.folder(base, for: "main") == base)
    }

    @Test func childGetsPlacesOfItsOwn() {
        #expect(ProfileScope.defaultsSuite(for: "k1") == "de.godsapp.lampion.profile.k1")
        #expect(ProfileScope.service("de.godsapp.lampion.plex", for: "k1") == "de.godsapp.lampion.plex.profile.k1")
        #expect(ProfileScope.folder(URL(filePath: "/daten"), for: "k1").path() == "/daten/Profiles/k1/")
    }
}
