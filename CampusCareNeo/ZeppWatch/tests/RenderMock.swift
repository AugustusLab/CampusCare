import AppKit
// Render the simulator's captured Zepp widget tree, without relying on a browser.
struct Widget: Decodable {
    let x,y,w,h,radius,text_size: CGFloat
    let text:String
    let color,normal_color:Int
}
func color(_ number:Int)->NSColor {
    NSColor(srgbRed:CGFloat(number >> 16)/255,green:CGFloat((number >> 8)&255)/255,blue:CGFloat(number&255)/255,alpha:1)
}
let base = URL(fileURLWithPath:CommandLine.arguments[1])
let target = URL(fileURLWithPath:CommandLine.arguments[2])
for width:CGFloat in [466,390] {
    let height:CGFloat = width == 466 ? 466 : 450
    for kind in ["month","week","detail","backup","policy"] {
        let path = base.appendingPathComponent("\(Int(width))-\(kind).json")
        let widgets = try JSONDecoder().decode([Widget].self,from:Data(contentsOf:path))
        let bitmap=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:Int(width*2),pixelsHigh:Int(height*2),bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        NSGraphicsContext.saveGraphicsState()
        let context=NSGraphicsContext(bitmapImageRep:bitmap)!
        NSGraphicsContext.current=context
        context.cgContext.scaleBy(x:2,y:2)
        let radius:CGFloat = width == 466 ? width/2:86
        NSColor.black.setFill()
        NSBezierPath(roundedRect:CGRect(x:0,y:0,width:width,height:height),xRadius:radius,yRadius:radius).fill()
        for widget in widgets {
            let rect=CGRect(x:widget.x,y:height-widget.y-widget.h,width:widget.w,height:widget.h)
            color(widget.normal_color).setFill()
            NSBezierPath(roundedRect:rect,xRadius:widget.radius,yRadius:widget.radius).fill()
            let attrs:[NSAttributedString.Key:Any] = [.font:NSFont.systemFont(ofSize:widget.text_size,weight:.medium),.foregroundColor:color(widget.color)]
            let size=widget.text.size(withAttributes:attrs)
            if size.width>widget.w { print("overflow",widget.text,widget.w,size.width) }
            widget.text.draw(at:CGPoint(x:rect.midX-size.width/2,y:rect.midY-size.height/2),withAttributes:attrs)
        }
        NSGraphicsContext.restoreGraphicsState()
        let name=(width == 466 ? "GTR4":"GTS4")+"-"+kind+"-模拟.png"
        try bitmap.representation(using:.png,properties:[:])!.write(to:target.appendingPathComponent(name))
    }
}
