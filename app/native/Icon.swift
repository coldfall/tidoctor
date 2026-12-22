import AppKit

let dir=URL(fileURLWithPath:CommandLine.arguments[1])
try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)

func draw(_ n:Int, template:Bool=false) -> Data {
    let image=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:n,pixelsHigh:n,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    let context=NSGraphicsContext(bitmapImageRep:image)!
    NSGraphicsContext.current=context
    let t=AffineTransform(scale:CGFloat(n)/100)
    (t as NSAffineTransform).concat()
    if !template {
        let base=NSBezierPath(roundedRect:NSRect(x:9,y:9,width:82,height:82),xRadius:19,yRadius:19)
        NSGraphicsContext.saveGraphicsState()
        let shadow=NSShadow()
        shadow.shadowColor=NSColor.black.withAlphaComponent(0.22)
        shadow.shadowBlurRadius=CGFloat(n)*0.023
        shadow.shadowOffset=NSSize(width:0,height:-CGFloat(n)*0.013)
        shadow.set()
        NSColor.systemTeal.setFill()
        base.fill()
        NSGraphicsContext.restoreGraphicsState()
        let gradient=NSGradient(starting:NSColor(srgbRed:0,green:0.63,blue:0.54,alpha:1),ending:NSColor(srgbRed:0,green:0.36,blue:0.32,alpha:1))!
        gradient.draw(in:base,angle:-75)
        base.lineWidth=0.6
        NSColor.white.withAlphaComponent(0.32).setStroke()
        base.stroke()
    } else {
        let zoom=AffineTransform(scale:1.35)
        (zoom as NSAffineTransform).concat()
        context.cgContext.translateBy(x:-13,y:-13)
    }
    let mark: NSColor = template ? .black:.white
    mark.setFill();mark.setStroke()
    let stem=NSBezierPath()
    stem.move(to:NSPoint(x:50,y:67))
    stem.curve(to:NSPoint(x:58,y:80),controlPoint1:NSPoint(x:49,y:76),controlPoint2:NSPoint(x:53,y:80))
    stem.lineCapStyle = .round
    stem.lineWidth=template ? 6:4.8
    stem.stroke()
    NSBezierPath(ovalIn:NSRect(x:35,y:43,width:30,height:28)).fill()
    NSBezierPath(ovalIn:NSRect(x:26,y:16,width:48,height:36)).fill()
    if template {context.cgContext.setBlendMode(.clear)}
    else {NSColor(srgbRed:0,green:0.47,blue:0.4,alpha:1).setStroke()}
    let pulse=NSBezierPath()
    pulse.move(to:NSPoint(x:31,y:34))
    for (x,y) in [(41,34),(46,44),(52,25),(58,38),(62,34),(69,34)] {
        pulse.line(to:NSPoint(x:x,y:y))
    }
    pulse.lineWidth=template ? 5.4:4
    pulse.lineJoinStyle = .round
    pulse.lineCapStyle = .round
    pulse.stroke()
    NSGraphicsContext.current=nil
    return image.representation(using:.png,properties:[:])!
}
for size in [16,32,128,256,512] {
    for scale in [1,2] {
        let name="icon_\(size)x\(size)"+(scale==2 ? "@2x":"")+".png"
        try draw(size*scale).write(to:dir.appendingPathComponent(name))
    }
}
let resources=URL(fileURLWithPath:CommandLine.arguments[2])
for scale in [1,2] {
    try draw(18*scale,template:true).write(to:resources.appendingPathComponent(scale==1 ? "MenuTemplate.png":"MenuTemplate@2x.png"))
}
