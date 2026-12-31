import SwiftUI

/// 录音列表：搜索、播放、重命名、分享、删除。
struct RecordingsListView: View {
    @ObservedObject var viewModel: RecorderViewModel
    @State private var recordingToRename: Recording?
    @State private var recordingToShare: Recording?
    @State private var renameText = ""
    @State private var showRenameAlert = false
    @State private var showError = false
    @State private var showLogShare = false

    var body: some View {
        NavigationStack {
            List {
                if viewModel.filteredRecordings.isEmpty {
                    emptyState
                        .listRowBackground(Color.clear)
                } else {
                    ForEach(viewModel.filteredRecordings) { recording in
                        RecordingRowView(viewModel: viewModel, recording: recording)
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button(role: .destructive) {
                                    viewModel.delete(recording)
                                } label: {
                                    Label("删除", systemImage: "trash")
                                }
                                Button {
                                    beginRename(recording)
                                } label: {
                                    Label("重命名", systemImage: "pencil")
                                }
                                .tint(.blue)
                            }
                            .swipeActions(edge: .leading, allowsFullSwipe: false) {
                                Button {
                                    recordingToShare = recording
                                } label: {
                                    Label("分享", systemImage: "square.and.arrow.up")
                                }
                                .tint(.orange)
                            }
                    }
                }
            }
            .navigationTitle("我的录音")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        DiagnosticLog.write("export diagnostics requested")
                        showLogShare = true
                    } label: {
                        Image(systemName: "doc.text")
                    }
                    .accessibilityLabel("导出诊断日志")
                }
            }
            .sheet(isPresented: $showLogShare) {
                ShareSheet(items: [DiagnosticLog.fileURL])
            }
            .searchable(text: $viewModel.searchText, prompt: "搜索录音名称")
            .sheet(item: $recordingToShare) { recording in
                ShareSheet(items: [recording.fileURL])
            }
            .alert("重命名录音", isPresented: $showRenameAlert) {
                TextField("录音名称", text: $renameText)
                Button("取消", role: .cancel) {}
                Button("保存") {
                    if let recording = recordingToRename {
                        viewModel.rename(recording, to: renameText)
                    }
                }
            }
            .alert("提示", isPresented: $showError) {
                Button("知道了", role: .cancel) { viewModel.dismissError() }
            } message: {
                Text(viewModel.errorMessage ?? "")
            }
            .onChange(of: viewModel.errorMessage) { newValue in
                showError = newValue != nil
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "mic.slash")
                .font(.system(size: 44))
                .foregroundStyle(.secondary)
            Text(viewModel.searchText.isEmpty ? "还没有录音" : "没有匹配的录音")
                .font(.headline)
            Text(viewModel.searchText.isEmpty ? "切换到「录音」标签开始录制" : "试试其他关键词")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 60)
    }

    private func beginRename(_ recording: Recording) {
        recordingToRename = recording
        renameText = recording.title
        showRenameAlert = true
    }
}
