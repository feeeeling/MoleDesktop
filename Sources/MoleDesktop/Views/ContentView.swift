import SwiftUI

struct ContentView: View {
    let state: AppState

    var body: some View {
        WorkbenchRootView(state: state)
    }
}
