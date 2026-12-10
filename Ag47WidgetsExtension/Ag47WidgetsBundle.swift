import SwiftUI
import WidgetKit

@main
struct Ag47WidgetsBundle: WidgetBundle {
    var body: some Widget {
        Ag47GalleryFrameWidget()
        Ag47CameraDeckWidget()
        if #available(iOS 18.0, *) {
            Ag47ShootControl()
            Ag47SuperSnapControl()
            Ag47DarkroomControl()
        }
    }
}
