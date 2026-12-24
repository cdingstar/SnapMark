import AppKit

extension NSFont {
    /// `NSFont.monospacedSystemFont` 和 `NSFont.monospacedDigitSystemFont` 的 Objective-C
    /// 声明将返回值标记为 nullable。Swift 导入时虽然呈现为非可选类型，
    /// 但在系统字体服务异常时运行时仍可能返回 nil（通过 ObjC 桥接），
    /// 这会导致 CoreText 在内部复制 attributes 字典时抛出
    /// `NSInvalidArgumentException`（attempt to insert nil object）。
    ///
    /// 此扩展通过 `as Any?` 桥接来检测底层 nil，并在必要时回退到 `NSFont.systemFont`。
    static func safeMonospacedSystemFont(ofSize size: CGFloat, weight: NSFont.Weight = .regular) -> NSFont {
        let mono: Any? = NSFont.monospacedSystemFont(ofSize: size, weight: weight)
        if mono is NSFont {
            return mono as! NSFont
        }
        return NSFont.systemFont(ofSize: size, weight: weight)
    }

    static func safeMonospacedDigitSystemFont(ofSize size: CGFloat, weight: NSFont.Weight = .regular) -> NSFont {
        let mono: Any? = NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
        if mono is NSFont {
            return mono as! NSFont
        }
        return NSFont.systemFont(ofSize: size, weight: weight)
    }
}
