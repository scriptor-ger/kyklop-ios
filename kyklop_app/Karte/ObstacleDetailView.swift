// Sheet showing an obstacle detected by the robot together with its photo.

import SwiftUI

/// Shows the obstacle photo if the robot provides one, otherwise a placeholder.
struct ObstacleDetailView: View {
    let obstacle: MapScene.Obstacle
    let configuration: RobotConfiguration
    /// Whether the robot can provide obstacle photos.
    let supportsImages: Bool

    @Environment(\.dismiss) private var dismiss
    @State private var phase: Phase = .loading

    /// Loading state of the obstacle photo.
    private enum Phase {
        case loading
        case loaded(UIImage)
        case unavailable
    }

    private var title: String {
        obstacle.label ?? String(localized: "map.obstacle.title", defaultValue: "Obstacle")
    }

    var body: some View {
        NavigationStack {
            Group {
                switch phase {
                case .loading:
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                case .loaded(let image):
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .clipShape(.rect(cornerRadius: 16))
                        .padding()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .accessibilityLabel(String(localized: "map.obstacle.photo", defaultValue: "Photo of the obstacle"))
                case .unavailable:
                    ContentUnavailableView(
                        String(localized: "map.obstacle.noPhoto.title", defaultValue: "No Photo"),
                        systemImage: "camera",
                        description: Text(String(
                            localized: "map.obstacle.noPhoto.description",
                            defaultValue: "The robot did not provide a photo of this obstacle. Obstacle photos may be turned off in Valetudo."
                        ))
                    )
                }
            }
            .safeAreaInset(edge: .bottom) {
                if let confidence = obstacle.confidence {
                    Text(String(
                        localized: "map.obstacle.confidence",
                        defaultValue: "Detected with \(confidence.formatted(.percent.precision(.fractionLength(0)))) confidence"
                    ))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.bottom)
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) {
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .task(id: obstacle.imageID) {
            await loadImage()
        }
    }

    private func loadImage() async {
        guard supportsImages, let id = obstacle.imageID else {
            phase = .unavailable
            return
        }
        phase = .loading
        if let data = try? await ValetudoClient().obstacleImage(id: id, configuration: configuration),
           let image = UIImage(data: data) {
            phase = .loaded(image)
        } else {
            phase = .unavailable
        }
    }
}
