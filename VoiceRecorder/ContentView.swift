import SwiftUI

struct ContentView: View {
    @StateObject private var viewModel = RecorderViewModel()

    var body: some View {
        TabView {
            RecordView(viewModel: viewModel)
                .tabItem {
                    Label("录音", systemImage: "mic.fill")
                }
            RecordingsListView(viewModel: viewModel)
                .tabItem {
                    Label("我的录音", systemImage: "list.bullet")
                }
        }
        .tint(.red)
    }
}
