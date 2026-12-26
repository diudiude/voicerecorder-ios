import SwiftUI

/// 录音时的实时电平柱状波形。
struct WaveformView: View {
    let levels: [Float]
    var active: Bool = false

    var body: some View {
        HStack(alignment: .center, spacing: 4) {
            ForEach(levels.indices, id: \.self) { index in
                Capsule()
                    .fill(active ? Color.red : Color.secondary.opacity(0.3))
                    .frame(width: 5, height: height(for: levels[index]))
                    .animation(.easeOut(duration: 0.08), value: levels[index])
            }
        }
        .frame(height: 56)
    }

    private func height(for level: Float) -> CGFloat {
        let clamped = max(0.02, min(1, level))
        return CGFloat(8 + clamped * 44)
    }
}
