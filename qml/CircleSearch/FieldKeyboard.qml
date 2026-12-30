import WebOSCoreCompositor 1.0

// In a file of its own, so that Circle Search also works with a compositor that
// has no InputMethodBridge. Words to search for stay as they were typed: the
// keyboard corrects them in any field but an address's.
InputMethodBridge {
    contentPurpose: 5 // url
    enterKeyType: 5 // search
}
