import WebOSCoreCompositor 1.0

// In a file of its own, so that the lock screen also works with a compositor
// that has no InputMethodBridge: only a hardware keyboard can be used then.
InputMethodBridge {
    contentHint: 0xc0 // password: hidden and sensitive
    contentPurpose: 8 // password
    enterKeyType: 2 // done
}
