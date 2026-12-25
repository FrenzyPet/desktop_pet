// Рисует фон установщика. Чтобы обновить оформление, запустить из Packaging/dmg:
// swift Scene.swift
// tiffutil -cathidpicheck bg.png bg@2x.png -out background.tiff
// Промежуточные bg.png и bg@2x.png в git не нужны, после сборки фона их можно удалить.
import AppKit

let src = CGImageSourceCreateWithURL(URL(fileURLWithPath:"../../Sources/DesktopPet/Sprites/seneca.png") as CFURL,nil)!
let sheet = CGImageSourceCreateImageAtIndex(src,0,nil)!
func color(_ hex:Int, _ alpha:Double = 1) -> NSColor {
    NSColor(srgbRed:CGFloat(hex >> 16 & 255)/255,green:CGFloat(hex >> 8 & 255)/255,blue:CGFloat(hex & 255)/255,alpha:alpha)
}
func draw(scale: Int) throws {
    let factor = CGFloat(scale)
    let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:640*scale,pixelsHigh:360*scale,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    bitmap.size = NSSize(width:640,height:360)
    NSGraphicsContext.saveGraphicsState()
    let context = NSGraphicsContext(bitmapImageRep: bitmap)!
    NSGraphicsContext.current = context
    let ctx = context.cgContext

    func box(_ x:Int,_ y:Int,_ w:Int,_ h:Int,_ hex:Int,_ alpha:Double=1) {
        ctx.setFillColor(color(hex,alpha).cgColor)
        ctx.fill(CGRect(x:x,y:360-y-h,width:w,height:h))
    }
    func gradient(_ top:Int,_ bottom:Int,_ start:Int,_ end:Int) {
        for row in stride(from:top,to:bottom,by:2) {
            var hex = 0
            for shift in [0,8,16] {
                let v0 = start >> shift & 255, v1 = end >> shift & 255
                hex |= (v0 + ((v1-v0)*(row-top+1))/(bottom-top)) << shift
            }
            box(0,row,640,min(2,bottom-row),hex)
        }
    }
    func glow(_ x:Int,_ y:Int,_ r:Int,_ hex:Int,_ alpha:Double) {
        let c = CGPoint(x:x,y:360-y)
        NSGradient(starting:color(hex,alpha),ending:color(hex,0))!.draw(fromCenter:c,radius:0,toCenter:c,radius:CGFloat(r),options:[])
    }
    func label(_ text:String,_ y:Int,_ size:CGFloat,_ weight:NSFont.Weight,_ hex:Int) {
        let base = NSFont.systemFont(ofSize:size,weight:weight)
        let font = NSFont(descriptor:base.fontDescriptor.withDesign(.rounded)!,size:size)!
        let string = NSAttributedString(string:text,attributes:[.font:font,.foregroundColor:color(hex)])
        let dim = string.size()
        string.draw(at:NSPoint(x:round((640-dim.width)*factor/2)/factor, y:round((360-CGFloat(y)-dim.height/2)*factor)/factor))
    }
    var seed: UInt64 = 21925
    func rand(_ n:Int) -> Int {
        seed = seed &* 6364136223846793005 &+ 1
        return Int(seed >> 32) % n
    }
    gradient(0,126,0x1C2443,0x394977)
    gradient(126,236,0x394977,0xD69999)
    glow(310,224,172,0xFFBD91,0.29)
    func star(_ x:Int,_ y:Int,_ n:Int,_ hex:Int) {
        box(x-n,y-3*n,n*2,n*6,hex)
        box(x-n*3,y-n,n*6,n*2,hex)
        if n>1 {box(x-n-1,y-n-1,2*n+2,2*n+2,hex,0.65); box(x-1,y-4*n,2,8*n,hex); box(x-4*n,y-1,8*n,2,hex)}
    }
    for _ in 0..<90 {
        let x = rand(319)*2, y = 10+rand(84)*2
        if abs(x-320)<170 && y<112 || abs(x-562)<30 && y<90 {continue}
        box(x,y,2,2,0xFDEBCA,0.20+0.12*Double(rand(5)))
    }
    for (x,y) in [(42,94),(130,36),(105,119),(478,38),(610,110),(202,143),(404,134)] {
        star(x,y,1,0xFFE4AD)
    }
    glow(567,44,54,0xFFF0AD,0.12)
    for y in -9...9 {for x in -9...9 {
        if x*x+y*y <= 82 && (x-4)*(x-4)+(y+3)*(y+3)>76 {
            box(566+x*2,44+y*2,2,2,0xFFE3A7)
        }
    }}
    func wisp(_ x:Int,_ y:Int,_ w:Int,_ hex:Int,_ opacity:Double) {
        box(x,y,w,4,hex,opacity)
        box(x+w/4,y-4,w/2,4,hex,opacity)
        box(x+w/3,y-8,w/4,4,hex,opacity)
        box(x-18,y+4,w/2,2,hex,opacity)
    }
    wisp(-22,64,114,0x8792C1,0.20); wisp(92,70,34,0x8792C1,0.14)
    wisp(586,88,84,0x8591C3,0.22)
    wisp(8,132,90,0xC0ACC8,0.17); wisp(404,162,94,0xCAB4D6,0.14)
    // Дальние крыши и окна.
    for layer in 0...1 {
        var left = -6
        while left<640 {
            let width = 12+rand(10)*2
            let rise = abs(left-320)/24
            let top = (layer==0 ? 206 : 224)-2*(rand(layer==0 ? 10 : 9)+rise)
            let ink = layer==0 ? 0x56527B : 0x383E63
            let a = layer==0 ? 0.47 : 0.8
            box(left,top,width,236-top,ink,a)
            if rand(2)==0 {box(left+4,top-6,6,6,ink,a)}
            for y in stride(from:top+4,to:232,by:8) {
                for x in stride(from:left+4,to:left+width-2,by:6) where rand(7)==0 {
                    box(x,y,2,4,0xFFCE94,layer==0 ? 0.38 : 0.62)
                }
            }
            left += width
        }
    }
    func house(_ x:Int,_ y:Int,_ width:Int,_ chimney:Int) {
        box(x,y,width,236-y,0x222944)
        box(chimney,y-40,10,40,0x202642)
        box(chimney-2,y-40,14,4,0x414766)
        for i in 0..<12 {
            box(x-4+i*2,y-2-i*2,width+8-i*4,2,0x282E50)
            box(x+width+2-i*2,y-2-i*2,4,2,0x656388)
        }
        box(x-4,y,width+8,4,0x191F39)
        for wx in stride(from:x+10,to:x+width-8,by:20) {
            for wy in stride(from:y+10,to:224,by:22) {
                let lit = rand(3)>0
                box(wx-2,wy-2,12,16,0x191F39)
                box(wx,wy,8,12,lit ? 0xECAE79 : 0x3B4269)
                box(wx,wy,8,4,lit ? 0xFFE0A6 : 0x505675)
                box(wx,wy+4,8,2,0x2F2C45)
                box(wx-2,wy+12,12,2,0x45496A)
                if lit {glow(wx+4,wy+4,14,0xFFB968,0.12)}
            }
        }
    }
    house(-18,186,78,26); house(600,190,84,622)
    // Светлый подоконник.
    gradient(234,360,0xC4CADB,0x9EABC7)
    box(0,232,640,2,0x222744)
    box(0,234,640,2,0xFFE2BB)
    box(0,236,640,2,0xE2D9CA)
    box(0,296,640,2,0x8B99B8)
    box(0,298,640,4,0xDADEEA)
    gradient(302,360,0xC1CBDC,0xACB9D2)
    for _ in 0..<25 {
        let x=rand(320)*2, y=244+rand(12)*4
        if abs(x-128)<60 || abs(x-512)<60 {continue}
        box(x,y,rand(12)*2+4,2,0xFDF3E1,0.24)
    }
    // Дом вокруг ярлыка «Программы». Центр проёма задан раскладкой Finder в DS_Store.
    func home(_ x: Int) {
        // Труба и деревянный фасад.
        box(x+44,84,18,38,0x38283F)
        box(x+48,88,10,26,0x8B5051)
        box(x+42,80,22,8,0x38283F)
        box(x+44,80,18,4,0xCE7260)
        box(x-78,132,156,114,0x302339)
        for i in 0..<12 {
            let half = min(74, 24+i*18)
            box(x-half,96+i*12,2*half,12,0x613947)
            box(x-half,98+i*12,2*half,8,0x915053)
            box(x-half,98+i*12,2*half,2,0xB96556)
        }
        // Два ската с подсвеченной кромкой.
        for i in 0..<15 {
            let y = 76+i*4
            for dx in [-6-i*6, i*6] {
                box(x+dx,y,6,18,0x302339)
                box(x+dx,y+2,6,12,0x9E4851)
                box(x+dx,y+2,6,8,0xE97658)
                box(x+dx,y+2,6,2,0xFFBB75)
            }
        }
        // Круглое окошко под коньком. Центральные ряд и столбец образуют переплёт.
        glow(x,114,26,0xFF9044,0.45)
        for dy in -5...5 {
            for dx in -5...5 {
                let radiusSquared = dx*dx + dy*dy
                guard radiusSquared <= 30 else { continue }
                let frame = radiusSquared > 20 || dx == 0 || dy == 0
                let glass = dy < 0 ? 0xFFF4BB : 0xFFCD76
                box(x+dx*2-1,113+dy*2,2,2,frame ? 0x502E39 : glass)
            }
        }
        // Свет из двери падает на порог и на подпись ярлыка.
        box(x-62,138,124,108,0x452837)
        box(x-60,140,120,106,0xC27753)
        box(x-56,144,112,92,0xFFB55F)
        glow(x,194,74,0xFFF1A9,1)
        box(x-56,236,112,6,0xE99958)
        box(x-80,242,160,6,0x4A2D40)
        box(x-60,242,120,4,0xFFD58D)
        box(x-86,248,30,4,0x43354F,0.35)
        box(x+56,248,30,4,0x43354F,0.35)
        for i in 0..<12 {
            box(x-56-i*2,246+i*4,112+i*4,4,0xFFDB94,Double(12-i)/16)
        }
    }
    home(512)
    func paw(_ x:Int,_ y:Int,_ a:Double) {
        let rows = ["0010100","0010100","1000001","1001001","0011100","0111110","0110110"]
        for (j,row) in rows.enumerated() {
            for (i,p) in row.enumerated() where p=="1" {box(x+i*2,y+j*2,2,2,0x535F85,a)}
        }
    }
    for (i,p) in [(194,272),(220,258),(246,266),(272,254)].enumerated(){paw(p.0,p.1,0.43+Double(i)*0.07)}
    box(252,238,104,4,0x353156,0.21); box(260,242,88,2,0x353156,0.2); box(268,244,72,2,0x353156,0.13)
    box(264,238,88,4,0x211F38,0.26)
    let index=15
    let frame = sheet.cropping(to:CGRect(x:index%2*64,y:index/2*48,width:64,height:48))!
    ctx.interpolationQuality = .none
    ctx.draw(frame,in:CGRect(x:232,y:360-244,width:128,height:96))
    // Стрелка.
    for dy in [2,0] {
        let ink = dy==0 ? 0xFFDB95 : 0x644055
        box(380,190+dy,36,6,ink)
        for i in 0..<5 {
            box(400+i*4,178+i*3+dy,8,6,ink)
            box(400+i*4,202-i*3+dy,8,6,ink)
        }
    }
    label("Сенека",46,39,.heavy,0xFFE6B7)
    star(222,46,2,0xFAD59A);star(418,46,2,0xFAD59A)
    label("Перетащи значок слева в «Программы»",84,15,.semibold,0xFAF8FF)
    label("«Кажется, я нашёл себе место»",330,14,.medium,0x3A4968)
    NSGraphicsContext.restoreGraphicsState()
    let path="bg"+(scale==2 ? "@2x" : "")+".png"
    try bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:path))
}
try draw(scale:1)
try draw(scale:2)
