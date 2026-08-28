import AppKit

extension ScreenSelectionView {
    func frozenImage(in localRect: CGRect) -> NSImage? {
        guard
            let snapshot = magnifier.screenSnapshot,
            bounds.width > 0,
            bounds.height > 0
        else {
            return nil
        }

        let rect = localRect.standardized.intersection(bounds)
        guard !rect.isNull, rect.width > 0, rect.height > 0 else { return nil }

        let scaleX = CGFloat(snapshot.width) / bounds.width
        let scaleY = CGFloat(snapshot.height) / bounds.height
        let minX = floor(rect.minX * scaleX)
        let maxX = ceil(rect.maxX * scaleX)
        let minY = floor((bounds.height - rect.maxY) * scaleY)
        let maxY = ceil((bounds.height - rect.minY) * scaleY)
        let snapshotBounds = CGRect(x: 0, y: 0, width: snapshot.width, height: snapshot.height)
        let cropRect = CGRect(
            x: minX,
            y: minY,
            width: maxX - minX,
            height: maxY - minY
        ).intersection(snapshotBounds)

        guard
            !cropRect.isNull,
            cropRect.width > 0,
            cropRect.height > 0,
            let cropped = snapshot.cropping(to: cropRect)
        else {
            return nil
        }

        return NSImage(
            cgImage: cropped,
            size: CGSize(width: cropped.width, height: cropped.height)
        )
    }

    func drawFrozenScreenSnapshot() {
        guard let snapshot = magnifier.screenSnapshot else { return }
        let image = NSImage(cgImage: snapshot, size: bounds.size)
        image.draw(in: bounds, from: .zero, operation: .copy, fraction: 1)
    }
}
