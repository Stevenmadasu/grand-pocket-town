import SpriteKit

/// Presentation only: renders a WorldState and forwards taps. Holds no game rules.
final class TownScene: SKScene {
    static let ts: CGFloat = 32
    weak var store: GameStore?

    private let world = SKNode()
    private let cam = SKCameraNode()
    private let night = SKSpriteNode(color: UIColor(red: 0.08, green: 0.07, blue: 0.25, alpha: 1), size: CGSize(width: 4000, height: 4000))
    private var npcNodes: [Int: SKNode] = [:]
    private let player = SKNode()
    private let playerSprite = SKSpriteNode()
    private let marker = SKShapeNode(rectOf: CGSize(width: 28, height: 28), cornerRadius: 6)
    private var gridH = 0
    private var built = false
    private var walking = false
    private var renderedInsideID: Int?
    private var renderedHomeFurniture: [PlacedFurniture] = []
    private var renderedFloorStyle = 0
    private var rainNode: SKNode?

    override init(size: CGSize) {
        super.init(size: size)
        scaleMode = .resizeFill
        backgroundColor = UIColor(red: 0.18, green: 0.35, blue: 0.2, alpha: 1)
        anchorPoint = CGPoint(x: 0.5, y: 0.5)
    }
    required init?(coder: NSCoder) { fatalError() }

    func point(_ t: Tile) -> CGPoint {
        CGPoint(x: CGFloat(t.x) * Self.ts + Self.ts / 2, y: CGFloat(gridH - 1 - t.y) * Self.ts + Self.ts / 2)
    }
    func tile(at p: CGPoint) -> Tile {
        Tile(x: Int(floor(p.x / Self.ts)), y: gridH - 1 - Int(floor(p.y / Self.ts)))
    }

    func build(_ w: WorldState) {
        removeAllChildren()
        world.removeAllChildren()
        cam.removeAllChildren()
        player.removeAction(forKey: "walk")
        playerSprite.removeAction(forKey: "bob")
        walking = false
        npcNodes = [:]
        renderedInsideID = w.player.insideID
        renderedHomeFurniture = w.player.homeFurniture
        renderedFloorStyle = w.player.homeFloorStyle
        addChild(world)
        addChild(cam)
        camera = cam
        night.zPosition = 900
        night.alpha = 0
        cam.addChild(night)
        rainNode = nil

        if let inID = w.player.insideID, let loc = w.location(inID) {
            buildInterior(w, loc: loc)
            return
        }
        backgroundColor = UIColor(red: 0.18, green: 0.35, blue: 0.2, alpha: 1)
        cam.setScale(0.78)
        gridH = w.height

        for y in 0..<w.height { for x in 0..<w.width {
            let t = Tile(x: x, y: y)
            let terr = w.terrainAt(t)
            let variant = (x * 7 + y * 13 + Int(w.seed % 97)) & 3
            let base = (terr == .tree || terr == .flower || terr == .wall) ? terr : terr
            let s = SKSpriteNode(texture: PixelArt.tile(base, variant: variant), size: CGSize(width: Self.ts, height: Self.ts))
            s.position = point(t)
            s.zPosition = terr == .tree ? 5 + CGFloat(y) * 0.01 : 0
            world.addChild(s)
        }}
        for loc in w.locations {
            let label = SKLabelNode(fontNamed: "Menlo-Bold")
            label.fontSize = 9
            label.fontColor = .white
            if loc.kind == .home && loc.id != w.player.homeID {
                let residents = w.presentNPCs.filter { $0.homeID == loc.id }.map(\.name)
                label.text = residents.isEmpty ? "Empty Cottage" : residents.joined(separator: " & ")
            } else {
                label.text = loc.name
            }
            let bottom = point(loc.origin.offset(1, loc.h - 1))
            if loc.kind != .park {
                let b = SKSpriteNode(texture: PixelArt.building(loc.kind, style: loc.styleSeed), size: CGSize(width: 96, height: 104))
                b.anchorPoint = CGPoint(x: 0.5, y: 4.0 / 52.0)
                b.position = CGPoint(x: bottom.x, y: bottom.y - Self.ts / 2)
                b.zPosition = 4
                world.addChild(b)
                label.position = CGPoint(x: bottom.x, y: bottom.y + Self.ts * 2 + 14)
            } else {
                label.position = CGPoint(x: bottom.x, y: bottom.y + Self.ts * 2 + 4)
            }
            let bg = SKShapeNode(rectOf: CGSize(width: label.frame.width + 10, height: 14), cornerRadius: 4)
            bg.fillColor = UIColor(white: 0, alpha: 0.45)
            bg.strokeColor = .clear
            bg.position = CGPoint(x: label.position.x, y: label.position.y + 3)
            bg.zPosition = 50
            label.zPosition = 51
            world.addChild(bg)
            world.addChild(label)
        }
        marker.strokeColor = UIColor(red: 1, green: 0.85, blue: 0.3, alpha: 0.9)
        marker.lineWidth = 2
        marker.fillColor = UIColor(red: 1, green: 0.85, blue: 0.3, alpha: 0.15)
        marker.zPosition = 2
        marker.alpha = 0
        world.addChild(marker)

        setupPlayerNode(at: w.player.pos, look: w.player.look)
        cam.position = player.position
        built = true
        sync(w, route: [])
    }

    private func buildInterior(_ w: WorldState, loc: Location) {
        gridH = InteriorLayout.height
        backgroundColor = UIColor(red: 0.10, green: 0.09, blue: 0.12, alpha: 1)
        cam.setScale(0.88)
        let layout = Interiors.layout(for: loc, world: w)
        for y in 0..<InteriorLayout.height { for x in 0..<InteriorLayout.width {
            let t = Tile(x: x, y: y)
            let isBorder = x == 0 || x == InteriorLayout.width - 1 || y == 0 || y == InteriorLayout.height - 1
            let tex: SKTexture
            if t == InteriorLayout.exitTile {
                tex = PixelArt.interiorFloor(loc.kind, variant: 0, homeStyle: loc.id == w.player.homeID ? w.player.homeFloorStyle : 0)
            } else if isBorder {
                tex = PixelArt.interiorWall()
            } else {
                tex = PixelArt.interiorFloor(loc.kind, variant: x + y, homeStyle: loc.id == w.player.homeID ? w.player.homeFloorStyle : 0)
            }
            let s = SKSpriteNode(texture: tex, size: CGSize(width: Self.ts, height: Self.ts))
            s.position = point(t)
            s.zPosition = 0
            world.addChild(s)
        }}
        for obj in layout.objects {
            let s = SKSpriteNode(texture: PixelArt.roomObject(obj.kind), size: CGSize(width: Self.ts, height: Self.ts))
            s.position = point(obj.pos)
            s.zPosition = obj.kind == .rug ? 1 : 4
            world.addChild(s)
            if obj.kind == .exitDoor || obj.kind == .workStation || obj.kind == .shopCounter || obj.kind == .bookshelf || obj.kind == .bed {
                let lbl = SKLabelNode(fontNamed: "Menlo-Bold")
                lbl.fontSize = 7
                lbl.fontColor = UIColor(white: 1, alpha: 0.85)
                lbl.text = obj.kind == .exitDoor ? "EXIT" : obj.title
                lbl.position = CGPoint(x: s.position.x, y: s.position.y + 18)
                lbl.zPosition = 40
                world.addChild(lbl)
            }
        }
        marker.strokeColor = UIColor(red: 1, green: 0.85, blue: 0.3, alpha: 0.9)
        marker.lineWidth = 2
        marker.fillColor = UIColor(red: 1, green: 0.85, blue: 0.3, alpha: 0.15)
        marker.zPosition = 2
        marker.alpha = 0
        world.addChild(marker)

        setupPlayerNode(at: w.player.interiorPos, look: w.player.look)
        cam.position = CGPoint(x: CGFloat(InteriorLayout.width) * Self.ts / 2, y: CGFloat(InteriorLayout.height) * Self.ts / 2)
        built = true
        sync(w, route: [])
    }

    private func setupPlayerNode(at tile: Tile, look: Appearance) {
        playerSprite.texture = PixelArt.character(look, frame: 0, isPlayer: true)
        playerSprite.size = CGSize(width: 32, height: 32)
        playerSprite.anchorPoint = CGPoint(x: 0.5, y: 0.3)
        let ring = SKShapeNode(ellipseOf: CGSize(width: 24, height: 9))
        ring.strokeColor = UIColor(red: 1, green: 0.85, blue: 0.3, alpha: 1)
        ring.lineWidth = 2
        ring.position = CGPoint(x: 0, y: -6)
        ring.run(.repeatForever(.sequence([.fadeAlpha(to: 0.3, duration: 0.6), .fadeAlpha(to: 1, duration: 0.6)])))
        player.removeAllChildren()
        player.addChild(ring)
        player.addChild(playerSprite)
        player.position = point(tile)
        player.zPosition = 20
        world.addChild(player)
    }

    func sync(_ w: WorldState, route: [Tile]) {
        guard built else { return }
        if w.player.insideID != renderedInsideID ||
           (w.player.insideID == w.player.homeID && (w.player.homeFurniture != renderedHomeFurniture || w.player.homeFloorStyle != renderedFloorStyle)) {
            walking = false
            build(w)
            return
        }
        let targetTile = w.player.insideID != nil ? w.player.interiorPos : w.player.pos
        // Player
        if !route.isEmpty {
            walking = true
            var acts: [SKAction] = []
            var prev = player.position
            for t in route {
                let p = point(t)
                let flip: CGFloat = p.x < prev.x ? -1 : (p.x > prev.x ? 1 : playerSprite.xScale)
                acts.append(.run { [weak self] in self?.playerSprite.xScale = flip })
                acts.append(.move(to: p, duration: 0.11))
                prev = p
            }
            player.removeAction(forKey: "walk")
            let look = w.player.look
            playerSprite.run(.repeatForever(.animate(with: [PixelArt.character(look, frame: 1, isPlayer: true),
                                                         PixelArt.character(look, frame: 0, isPlayer: true)], timePerFrame: 0.12)), withKey: "bob")
            player.run(.sequence(acts + [.run { [weak self] in
                self?.walking = false
                self?.playerSprite.removeAction(forKey: "bob")
                self?.playerSprite.texture = PixelArt.character(look, frame: 0, isPlayer: true)
                self?.marker.run(.fadeOut(withDuration: 0.3))
            }]), withKey: "walk")
        } else if !walking {
            player.position = point(targetTile)
        }

        if let inID = w.player.insideID, let loc = w.location(inID) {
            let positions = Interiors.npcPositions(in: loc, world: w)
            var seen = Set<Int>()
            for n in w.npcs where n.present && n.insideID == inID {
                seen.insert(n.id)
                let node = npcNodes[n.id] ?? makeNPC(n)
                let target = point(positions[n.id] ?? InteriorLayout.entryTile)
                node.position = target
                node.zPosition = 15
                node.alpha = 1
                let bubble = node.childNode(withName: "b") as! SKLabelNode
                bubble.text = n.activity.hasPrefix("Working") ? "🔨" : n.activity == "Sleeping" ? "💤" : ""
            }
            for (id, node) in npcNodes where !seen.contains(id) {
                node.removeFromParent()
                npcNodes[id] = nil
            }
            night.alpha = 0
            return
        }

        // NPCs
        var seen = Set<Int>()
        let outdoorGroups = Dictionary(grouping: w.npcs.filter { $0.present && $0.insideID == nil }, by: \.pos)
        for n in w.npcs where n.present {
            seen.insert(n.id)
            let node = npcNodes[n.id] ?? makeNPC(n)
            var target = point(n.pos)
            if n.insideID == nil, let group = outdoorGroups[n.pos], group.count > 1, let idx = group.firstIndex(where: { $0.id == n.id }) {
                let spread = CGFloat(idx) - CGFloat(group.count - 1) / 2.0
                target.x += spread * 14
            }
            let sprite = node.childNode(withName: "s") as! SKSpriteNode
            if node.position != target {
                if target.x != node.position.x { sprite.xScale = target.x < node.position.x ? -1 : 1 }
                let d = hypot(target.x - node.position.x, target.y - node.position.y)
                node.removeAction(forKey: "m")
                if d > Self.ts * 3 { node.position = target } else {
                    node.run(.move(to: target, duration: 0.5), withKey: "m")
                    sprite.run(.sequence([.setTexture(PixelArt.character(n.look, frame: 1)), .wait(forDuration: 0.25), .setTexture(PixelArt.character(n.look, frame: 0))]))
                }
            }
            node.zPosition = 10 + CGFloat(n.pos.y) * 0.01
            node.run(.fadeAlpha(to: n.insideID == nil ? 1 : 0, duration: 0.3))
            let bubble = node.childNode(withName: "b") as! SKLabelNode
            bubble.text = n.activity.hasPrefix("Working") ? "🔨" : n.activity == "Sleeping" ? "💤" : (n.activity.hasPrefix("Spending") ? "💬" : "")
        }
        for (id, node) in npcNodes where !seen.contains(id) {
            node.run(.sequence([.fadeOut(withDuration: 0.6), .removeFromParent()]))
            npcNodes[id] = nil
        }

        // Day / night tint
        let m = Double(w.minute)
        let dark: Double
        switch m {
        case ..<300: dark = 0.55
        case 300..<420: dark = 0.55 * (1 - (m - 300) / 120)
        case 420..<1080: dark = 0
        case 1080..<1260: dark = 0.55 * (m - 1080) / 180
        default: dark = 0.55
        }
        night.run(.fadeAlpha(to: CGFloat(dark), duration: 0.5))
        syncRain(w.weather == .rainy)
    }

    private func syncRain(_ raining: Bool) {
        if raining && rainNode == nil {
            let r = SKNode()
            r.zPosition = 850
            for i in 0..<28 {
                let drop = SKSpriteNode(color: UIColor(red: 0.65, green: 0.82, blue: 1, alpha: 0.45), size: CGSize(width: 1.5, height: 8))
                let x = CGFloat((i * 53) % 360) - 180
                let y = CGFloat((i * 97) % 640) - 320
                drop.position = CGPoint(x: x, y: y)
                let fall = SKAction.moveBy(x: -18, y: -140, duration: 0.7)
                let reset = SKAction.moveBy(x: 18, y: 140, duration: 0)
                drop.run(.repeatForever(.sequence([fall, reset])))
                r.addChild(drop)
            }
            cam.addChild(r)
            rainNode = r
        } else if !raining, let r = rainNode {
            r.removeFromParent()
            rainNode = nil
        }
    }

    private func makeNPC(_ n: NPC) -> SKNode {
        let node = SKNode()
        let s = SKSpriteNode(texture: PixelArt.character(n.look, frame: 0), size: CGSize(width: 32, height: 32))
        s.anchorPoint = CGPoint(x: 0.5, y: 0.3)
        s.name = "s"
        node.addChild(s)
        let name = SKLabelNode(fontNamed: "Menlo-Bold")
        name.fontSize = 8
        name.text = n.name
        name.fontColor = .white
        name.position = CGPoint(x: 0, y: -16)
        node.addChild(name)
        let b = SKLabelNode(text: "")
        b.name = "b"
        b.fontSize = 11
        b.position = CGPoint(x: 11, y: 14)
        node.addChild(b)
        node.position = point(n.pos)
        node.alpha = 0
        world.addChild(node)
        npcNodes[n.id] = node
        return node
    }

    func showMarker(_ t: Tile) {
        marker.position = point(t)
        marker.removeAllActions()
        marker.alpha = 1
    }

    override func update(_ currentTime: TimeInterval) {
        guard built else { return }
        if renderedInsideID != nil {
            let center = CGPoint(x: CGFloat(InteriorLayout.width) * Self.ts / 2, y: CGFloat(InteriorLayout.height) * Self.ts / 2 - 20)
            cam.position.x += (center.x - cam.position.x) * 0.18
            cam.position.y += (center.y - cam.position.y) * 0.18
            return
        }
        // Smooth camera follow, clamped to the map (accounting for camera scale and HUD/bottom bar).
        let mapW = CGFloat(store?.world?.width ?? 18) * Self.ts, mapH = CGFloat(gridH) * Self.ts
        let s = cam.xScale
        var target = player.position
        let halfW = (size.width * s) / 2, halfH = (size.height * s) / 2
        target.x = mapW > halfW * 2 ? min(max(target.x, halfW), mapW - halfW) : mapW / 2
        target.y = mapH > halfH * 2 ? min(max(target.y, halfH - 160 * s), mapH - halfH + 95 * s) : mapH / 2
        cam.position.x += (target.x - cam.position.x) * 0.12
        cam.position.y += (target.y - cam.position.y) * 0.12
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let t = touches.first else { return }
        let p = t.location(in: world)
        if let w = store?.world, let inID = w.player.insideID, let loc = w.location(inID) {
            let positions = Interiors.npcPositions(in: loc, world: w)
            let hit = w.npcs.filter { $0.present && $0.insideID == inID }.min { a, b in
                let pa = point(positions[a.id] ?? InteriorLayout.entryTile)
                let pb = point(positions[b.id] ?? InteriorLayout.entryTile)
                return hypot(pa.x - p.x, pa.y + 6 - p.y) < hypot(pb.x - p.x, pb.y + 6 - p.y)
            }
            if let hit {
                let ph = point(positions[hit.id] ?? InteriorLayout.entryTile)
                if hypot(ph.x - p.x, ph.y + 6 - p.y) < 22 {
                    store?.tap(npc: hit.id)
                    return
                }
            }
            let tile = tile(at: p)
            showMarker(tile)
            store?.tap(interiorTile: tile)
            return
        }
        // Prefer an NPC sprite under the finger (sprites are taller than one tile).
        if let w = store?.world {
            let hit = w.npcs.filter { $0.present && $0.insideID == nil }.min { a, b in
                hypot(point(a.pos).x - p.x, point(a.pos).y + 6 - p.y) < hypot(point(b.pos).x - p.x, point(b.pos).y + 6 - p.y)
            }
            if let hit, hypot(point(hit.pos).x - p.x, point(hit.pos).y + 6 - p.y) < 22 {
                store?.tap(npc: hit.id)
                return
            }
        }
        let tile = tile(at: p)
        showMarker(tile)
        store?.tap(tile: tile)
    }
}
