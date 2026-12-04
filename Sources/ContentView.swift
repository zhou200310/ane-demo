import SwiftUI
import UIKit

struct ContentView: View {
    @StateObject private var engine = CameraEngine()

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            CameraPreview(image: engine.frame)
                .ignoresSafeArea()

            if engine.frame == nil {
                VStack(spacing: 14) {
                    ProgressView().tint(.white)
                    Text(engine.status)
                        .font(.system(size: 15, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.75))
                }
            }

            VStack {
                // 顶部数据条
                HStack(spacing: 10) {
                    metric(title: "帧率", value: String(format: "%.0f", engine.fps), unit: "fps")
                    metric(title: "单帧耗时", value: String(format: "%.1f", engine.procMs), unit: "ms")
                    metric(title: "分辨率", value: engine.resolution, unit: "")
                }
                .padding(.horizontal, 12)
                .padding(.top, 8)

                Spacer()

                // 底部模式切换
                HStack(spacing: 8) {
                    ForEach(BackgroundMode.allCases) { m in
                        Button {
                            engine.mode = m
                        } label: {
                            Text(m.rawValue)
                                .font(.system(size: 14, weight: .semibold, design: .rounded))
                                .padding(.horizontal, 16)
                                .padding(.vertical, 9)
                                .background(
                                    Capsule().fill(engine.mode == m ? Color.white : Color.white.opacity(0.18))
                                )
                                .foregroundStyle(engine.mode == m ? Color.black : Color.white)
                        }
                    }
                }
                .padding(.bottom, 26)

                Text("人体分割由 Vision 驱动，模型跑在神经网络引擎上")
                    .font(.system(size: 11, weight: .regular, design: .rounded))
                    .foregroundStyle(.white.opacity(0.55))
                    .padding(.bottom, 12)
            }
        }
        .onAppear { engine.start() }
        .onDisappear { engine.stop() }
    }

    private func metric(title: String, value: String, unit: String) -> some View {
        VStack(spacing: 2) {
            Text(title)
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.55))
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value)
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .monospacedDigit()
                if !unit.isEmpty {
                    Text(unit)
                        .font(.system(size: 10, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.6))
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Color.white.opacity(0.12), lineWidth: 0.5)
                )
        )
    }
}

#Preview {
    ContentView()
}

struct CameraPreview: UIViewRepresentable {
    let image: UIImage?

    func makeUIView(context: Context) -> UIImageView {
        let v = UIImageView()
        v.contentMode = .scaleAspectFill
        v.clipsToBounds = true
        v.backgroundColor = .black
        return v
    }

    func updateUIView(_ v: UIImageView, context: Context) {
        if v.image !== image { v.image = image }
    }
}
