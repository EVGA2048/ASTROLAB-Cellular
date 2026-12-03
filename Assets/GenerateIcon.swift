import AppKit
let args=CommandLine.arguments
let path=args[1]
func draw(_ size:Int)->Data?{
 let rep=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:size,pixelsHigh:size,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
 NSGraphicsContext.saveGraphicsState()
 NSGraphicsContext.current=NSGraphicsContext(bitmapImageRep:rep)
 let ctx=NSGraphicsContext.current!.cgContext
 ctx.scaleBy(x:CGFloat(size)/1024,y:CGFloat(size)/1024)
 let r=CGRect(x:99,y:99,width:826,height:826)
 let tile=NSBezierPath()
 let k:CGFloat=170
 tile.move(to:CGPoint(x:r.minX+k,y:r.minY))
 tile.line(to:CGPoint(x:r.maxX,y:r.minY))
 tile.line(to:CGPoint(x:r.maxX,y:r.maxY-k))
 tile.curve(to:CGPoint(x:r.maxX-k,y:r.maxY),controlPoint1:CGPoint(x:r.maxX,y:r.maxY-k*0.4477),controlPoint2:CGPoint(x:r.maxX-k*0.4477,y:r.maxY))
 tile.line(to:CGPoint(x:r.minX+k,y:r.maxY))
 tile.curve(to:CGPoint(x:r.minX,y:r.maxY-k),controlPoint1:CGPoint(x:r.minX+k*0.4477,y:r.maxY),controlPoint2:CGPoint(x:r.minX,y:r.maxY-k*0.4477))
 tile.line(to:CGPoint(x:r.minX,y:r.minY+k))
 tile.curve(to:CGPoint(x:r.minX+k,y:r.minY),controlPoint1:CGPoint(x:r.minX,y:r.minY+k*0.4477),controlPoint2:CGPoint(x:r.minX+k*0.4477,y:r.minY))
 tile.close()
 NSColor(calibratedWhite:0.94,alpha:1).setFill();tile.fill()
 ctx.saveGState();tile.addClip()
 let cs=CGColorSpaceCreateDeviceRGB()
 let g=CGGradient(colorsSpace:cs,colors:[NSColor.white.cgColor,NSColor(calibratedWhite:0.84,alpha:1).cgColor] as CFArray,locations:[0,1])!
 ctx.drawLinearGradient(g,start:CGPoint(x:130,y:915),end:CGPoint(x:900,y:100),options:[])
 ctx.restoreGState()
 NSColor(calibratedWhite:0.77,alpha:1).setStroke();tile.lineWidth=3;tile.stroke()
 let blue=NSColor(srgbRed:0.13,green:0.28,blue:0.82,alpha:1)
 let navy=NSColor(srgbRed:0.15,green:0.18,blue:0.24,alpha:1)
 navy.setFill()
 // ascending rectangular bars form a recognizable cellular signal symbol
 for i in 0..<4{NSBezierPath(rect:CGRect(x:258+i*127,y:337,width:91,height:116+i*98)).fill()}
 blue.setFill()
 let corner=NSBezierPath();corner.move(to:CGPoint(x:925,y:99));corner.line(to:CGPoint(x:925,y:303));corner.line(to:CGPoint(x:721,y:99));corner.close()
 ctx.saveGState();tile.addClip();corner.fill();ctx.restoreGState()
 NSGraphicsContext.restoreGraphicsState()
 return rep.representation(using:.png,properties:[:])
}
for base in [16,32,128,256,512]{for scale in [1,2]{let name="icon_\(base)x\(base)"+(scale==2 ? "@2x":"")+".png";try draw(base*scale)!.write(to:URL(fileURLWithPath:path+"/"+name))}}
