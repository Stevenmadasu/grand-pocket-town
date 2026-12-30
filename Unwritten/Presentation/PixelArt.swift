import UIKit
import SpriteKit

/// Procedurally drawn pixel art. All visuals are generated at runtime — no asset files.
enum PixelArt {
    static func hex(_ v: UInt32) -> UIColor {
        UIColor(red: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }

    static let skins: [UInt32] = [0xF6D2B0, 0xE0AC85, 0xC68B5E, 0x8D5A3B, 0x5E3A26]
    static let hairs: [UInt32] = [0x2B1D14, 0x5A3A22, 0xA8642A, 0xE2C06B, 0x9E2B25, 0x3D3D46, 0xD8D8E0]
    static let shirts: [UInt32] = [0xE4574F, 0x4F8FE4, 0x58B368, 0xE8B33A, 0x9A5FD0, 0xE07AAE, 0x3FB7B0, 0xF08A3C]
    static let roofs: [LocationKind: UInt32] = [.home: 0xB5523B, .cafe: 0xD9824A, .workshop: 0x6B6F7A, .market: 0x3E9A62, .library: 0x4A5FA8, .tavern: 0x7A3E2E, .park: 0x5DA14B]

    private static var cache: [String: SKTexture] = [:]

    /// Draws into a pixel grid with a top-left origin.
    static func image(_ w: Int, _ h: Int, _ draw: (_ fill: (Int, Int, Int, Int, UInt32) -> Void) -> Void) -> CGImage {
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.interpolationQuality = .none
        draw { x, y, cw, ch, color in
            ctx.setFillColor(hex(color).cgColor)
            ctx.fill(CGRect(x: x, y: h - y - ch, width: cw, height: ch))
        }
        return ctx.makeImage()!
    }

    static func texture(_ key: String, _ make: () -> CGImage) -> SKTexture {
        if let t = cache[key] { return t }
        let t = SKTexture(cgImage: make())
        t.filteringMode = .nearest
        cache[key] = t
        return t
    }

    static func tile(_ t: Terrain, variant: Int) -> SKTexture {
        texture("tile\(t.rawValue)-\(variant % 4)") {
            image(16, 16) { f in
                let v = variant % 4
                switch t {
                case .grass, .flower, .tree, .wall:
                    f(0, 0, 16, 16, v % 2 == 0 ? 0x7CC45A : 0x76BE55)
                    for k in 0..<5 { f((k * 7 + v * 3) % 15, (k * 5 + v * 4) % 15, 1, 2, 0x5FA544) }
                    if t == .flower {
                        let petals: [UInt32] = [0xF5E35A, 0xF27BA8, 0xFFFFFF, 0xB98CF0]
                        for k in 0..<3 {
                            let x = (k * 5 + v * 2) % 13 + 1, y = (k * 6 + v * 5) % 12 + 2
                            f(x, y + 1, 1, 2, 0x3F8A35); f(x - 1, y, 3, 1, petals[(k + v) % 4]); f(x, y - 1, 1, 3, petals[(k + v) % 4])
                        }
                    }
                    if t == .tree {
                        f(7, 11, 2, 5, 0x6B4226)
                        f(3, 2, 10, 9, 0x2F7D3A); f(2, 4, 12, 5, 0x2F7D3A); f(5, 1, 6, 1, 0x2F7D3A)
                        f(5, 3, 4, 3, 0x46A04C); f(4, 4, 2, 2, 0x5BBA5B)
                    }
                case .road:
                    f(0, 0, 16, 16, 0xC9B593)
                    for k in 0..<4 { f((k * 5 + v) % 15, (k * 7 + v * 3) % 15, 2, 1, 0xB39E7A) }
                case .path:
                    f(0, 0, 16, 16, 0xD9C9A3); f(1, 1, 6, 6, 0xCDBB93); f(9, 9, 6, 6, 0xCDBB93)
                case .door:
                    f(0, 0, 16, 16, 0xC9B593)
                case .water:
                    f(0, 0, 16, 16, 0x4A9AD8)
                    f((v * 4) % 10 + 1, 4, 4, 1, 0x8CC8F2); f((v * 3 + 6) % 10 + 2, 10, 5, 1, 0x8CC8F2)
                }
            }
        }
    }

    static func building(_ kind: LocationKind, style: Int) -> SKTexture {
        texture("bld-\(kind.rawValue)-\(style % 6)") {
            image(48, 52) { f in
                let roof = roofs[kind]!
                let wall: UInt32 = [0xF1E4C8, 0xE8D3B0, 0xDCCDB8, 0xF4D9C6, 0xE3E0D0, 0xEBD7A8][style % 6]
                // shadow + walls
                f(2, 48, 46, 4, 0x5C8F45)
                f(3, 22, 42, 28, wall)
                f(3, 22, 2, 28, 0xC9B79A); f(43, 22, 2, 28, 0xC9B79A)
                // roof
                for r in 0..<12 { f(1 + max(0, 11 - r) / 2, 10 + r, 46 - max(0, 11 - r), 1, roof) }
                f(6, 3, 36, 7, roof)
                f(1, 21, 46, 2, 0x3A2A22)
                for k in stride(from: 4, to: 44, by: 6) { f(k, 12, 1, 9, 0x00000022 | 0x2A1F1A) }
                if kind == .home && style % 2 == 0 { f(34, 0, 5, 8, 0x8E5A44) } // chimney
                // door (bottom centre, matches the simulation door tile)
                f(19, 36, 10, 14, 0x6B4226); f(20, 37, 8, 13, 0x8A5A34); f(26, 43, 1, 2, 0xF2C94C)
                // windows
                for wx in [7, 32] { f(wx, 28, 9, 8, 0x3A2A22); f(wx + 1, 29, 7, 6, 0x9FD4F0); f(wx + 4, 29, 1, 6, 0x3A2A22) }
                // signage
                switch kind {
                case .cafe: f(18, 24, 12, 8, 0x6B4226); f(21, 26, 5, 4, 0xFFFFFF); f(26, 27, 2, 2, 0xFFFFFF)
                case .workshop: f(18, 24, 12, 8, 0x3A3A40); f(20, 27, 8, 2, 0xC0C4CC); f(23, 25, 2, 6, 0x8A5A34)
                case .market:
                    for k in 0..<6 { f(3 + k * 7, 20, 7, 4, k % 2 == 0 ? 0xFFFFFF : 0xE4574F) }
                    f(18, 25, 12, 7, 0x6B4226); f(20, 27, 3, 3, 0xE4574F); f(25, 27, 3, 3, 0xE8B33A)
                case .library: f(18, 24, 12, 8, 0x2E3A6B); f(20, 26, 4, 5, 0xF1E4C8); f(24, 26, 4, 5, 0xE8D3B0)
                case .tavern: f(18, 24, 12, 8, 0x5C3317); f(21, 26, 6, 4, 0xF2C94C); f(22, 27, 4, 2, 0xFFF3B0)
                default: break
                }
            }
        }
    }

    /// 16x16 villager; frame 0/1 for a simple walk bob.
    static func character(_ look: Appearance, frame: Int, isPlayer: Bool = false) -> SKTexture {
        texture("chr-\(look.skin)-\(look.hair)-\(look.shirt)-\(look.hairStyle)-\(frame)-\(isPlayer)") { characterImage(look, frame: frame, isPlayer: isPlayer) }
    }

    static func characterImage(_ look: Appearance, frame: Int, isPlayer: Bool = false) -> CGImage {
        image(16, 16) { f in
            let skin = skins[look.skin % skins.count], hair = hairs[look.hair % hairs.count]
            let shirt = shirts[look.shirt % shirts.count]
            let b = frame % 2
            f(4, 14, 8, 2, 0x00000000 | 0x4E7A3B)        // shadow
            f(5, 11 + b, 2, 3 - b, 0x3A3550); f(9, 11 + (1 - b), 2, 3 - (1 - b), 0x3A3550) // legs
            f(4, 7, 8, 5, UInt32(shirt))                   // body
            f(3, 8, 1, 3, skin); f(12, 8, 1, 3, skin)       // arms
            if isPlayer { f(4, 7, 8, 1, 0xF2C94C) }        // scarf marks the player
            f(5, 2, 6, 5, skin)                             // head
            f(6, 4, 1, 1, 0x2A1F1A); f(9, 4, 1, 1, 0x2A1F1A)
            switch look.hairStyle % 3 {
            case 0: f(5, 1, 6, 2, hair); f(4, 2, 1, 3, hair); f(11, 2, 1, 3, hair)
            case 1: f(5, 1, 6, 2, hair); f(4, 2, 1, 6, hair); f(11, 2, 1, 6, hair)
            default: f(5, 0, 6, 3, hair); f(7, -1, 2, 1, hair)
            }
        }
    }

    static func playerLook() -> Appearance { Appearance(skin: 1, hair: 1, shirt: 0, hairStyle: 0) }

    /// 16x16 interior floor tile tailored to the building type.
    static func interiorFloor(_ kind: LocationKind, variant: Int, homeStyle: Int = 0) -> SKTexture {
        texture("ifloor-\(kind.rawValue)-\(variant & 3)-\(homeStyle)") {
            image(16, 16) { f in
                let base: UInt32
                let line: UInt32
                switch kind {
                case .cafe: base = (variant & 1 == 0) ? 0xE6D3B3 : 0xD7BE98; line = 0xC2A77D
                case .market: base = 0xDFD6C7; line = 0xC8BEB0
                case .workshop: base = 0x9E7550; line = 0x7A5638
                case .library: base = 0x8B5A3C; line = 0x6B4226
                case .tavern: base = 0x7A4E2D; line = 0x59371E
                default:
                    switch homeStyle % 3 {
                    case 1: base = (variant & 1 == 0) ? 0xE8DEC8 : 0xC9B99B; line = 0xB09E80
                    case 2: base = 0x78808C; line = 0x5E6670
                    default: base = 0xC99B6B; line = 0xA87C4F
                    }
                }
                f(0, 0, 16, 16, base)
                f(0, 7, 16, 1, line); f(0, 15, 16, 1, line)
                if variant % 2 == 0 { f(7, 0, 1, 7, line) } else { f(11, 8, 1, 7, line) }
            }
        }
    }

    static func interiorWall() -> SKTexture {
        texture("iwall") {
            image(16, 16) { f in
                f(0, 0, 16, 16, 0x4A3A35)
                f(0, 12, 16, 4, 0x6E554B)
                f(0, 11, 16, 1, 0x2F231F)
                f(2, 2, 12, 8, 0x5A4740)
            }
        }
    }

    /// 16x16 interactive furniture / station sprite.
    static func roomObject(_ kind: RoomObjectKind) -> SKTexture {
        texture("obj-\(kind.rawValue)") {
            image(16, 16) { f in
                switch kind {
                case .exitDoor:
                    f(2, 2, 12, 12, 0x8A5A34)
                    f(4, 4, 8, 8, 0xF2C94C)
                    f(6, 6, 4, 4, 0x6B4226)
                case .bed:
                    f(1, 2, 14, 12, 0x6B4226)
                    f(2, 3, 12, 4, 0xF4EFE6) // pillow
                    f(2, 7, 12, 6, 0xD96552) // blanket
                    f(2, 7, 12, 1, 0xFFFFFF)
                case .bookshelf:
                    f(1, 1, 14, 14, 0x6B4226)
                    f(2, 2, 12, 4, 0x3D2618); f(2, 8, 12, 4, 0x3D2618)
                    f(3, 3, 2, 3, 0xE4574F); f(6, 3, 2, 3, 0x4A78B8); f(9, 3, 2, 3, 0xE8B33A); f(11, 3, 2, 3, 0x5EA36B)
                    f(3, 9, 2, 3, 0x5EA36B); f(6, 9, 3, 3, 0xD97742); f(10, 9, 3, 3, 0x4A78B8)
                case .shopCounter:
                    f(1, 3, 14, 10, 0x8A5A34)
                    f(1, 2, 14, 3, 0xD8C3A5)
                    f(3, 1, 3, 2, 0xE4574F); f(7, 1, 3, 2, 0x5EA36B); f(11, 1, 2, 2, 0xF2C94C)
                case .workStation:
                    f(1, 3, 14, 10, 0x545966)
                    f(2, 2, 12, 3, 0xB8C0CC)
                    f(4, 1, 3, 2, 0xF2C94C); f(9, 1, 4, 2, 0x3B7A8C)
                case .table:
                    f(2, 4, 12, 8, 0x9E6B43)
                    f(3, 5, 10, 6, 0xB88256)
                    f(4, 12, 2, 3, 0x6B4226); f(10, 12, 2, 3, 0x6B4226)
                case .desk:
                    f(1, 3, 14, 9, 0x7A4E2D)
                    f(2, 4, 12, 5, 0x9E6B43)
                    f(4, 5, 4, 3, 0xF4EFE6) // paper
                    f(10, 5, 2, 2, 0xF2C94C) // ink/lamp
                case .coffeeMaker:
                    f(3, 3, 10, 11, 0x8A5A34)
                    f(5, 2, 6, 6, 0x3A3A40)
                    f(6, 4, 4, 3, 0x6B4226)
                    f(7, 2, 2, 1, 0xE4574F)
                case .armchair:
                    f(2, 3, 12, 10, 0xB85446)
                    f(4, 5, 8, 6, 0xD96552)
                    f(2, 4, 2, 7, 0x8C3B30); f(12, 4, 2, 7, 0x8C3B30)
                case .plant:
                    f(5, 10, 6, 5, 0xB86240)
                    f(3, 4, 10, 6, 0x3E7B42)
                    f(5, 2, 6, 5, 0x5EA36B)
                case .rug:
                    f(1, 2, 14, 12, 0x8C3B30)
                    f(2, 3, 12, 10, 0xD96552)
                    f(4, 5, 8, 6, 0xE8B33A)
                case .lamp:
                    f(6, 9, 4, 5, 0x8A6D3B)
                    f(4, 3, 8, 6, 0xF2C94C)
                    f(5, 2, 6, 2, 0xFFF3B0)
                case .stove:
                    f(2, 2, 12, 12, 0x3A3A40)
                    f(3, 3, 4, 4, 0x1F1F24); f(9, 3, 4, 4, 0x1F1F24)
                    f(4, 9, 8, 4, 0xE4574F)
                    f(5, 10, 6, 2, 0xF2C94C)
                }
            }
        }
    }
}
