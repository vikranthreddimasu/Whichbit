import os

/// Only static stage names are emitted, never notebook or request content.
enum Performance {
    private static let log = OSSignposter(subsystem:"studio.folio.localnotebook",category:"Research")
    static func begin(_ name: StaticString) -> OSSignpostIntervalState {
        log.beginInterval(name,id:log.makeSignpostID())
    }
    static func end(_ name: StaticString,_ state: OSSignpostIntervalState) {
        log.endInterval(name,state)
    }
    static func event(_ name: StaticString) { log.emitEvent(name) }
}
