//@ pragma IconTheme MacOS-Like-Light
import Quickshell

// Dynamic island plus the separate dock. The old control center is not loaded.
ShellRoot {
    Variants {
        model: Quickshell.screens
        delegate: Island {}
    }

    Dock {}
    Launcher {}
    ClipboardHistory {}

}
