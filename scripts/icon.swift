import AppKit
let dir=URL(fileURLWithPath:CommandLine.arguments[1])
for size in [16,32,128,256,512]{
 for scale in [1,2]{
  let n=size*scale
  let bitmap=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:n,pixelsHigh:n,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
  NSGraphicsContext.saveGraphicsState()
  NSGraphicsContext.current=NSGraphicsContext(bitmapImageRep:bitmap)!
  let ctx=NSGraphicsContext.current!.cgContext
  ctx.scaleBy(x:CGFloat(n)/1024,y:CGFloat(n)/1024)
  let path=NSBezierPath(roundedRect:NSRect(x:78,y:78,width:868,height:868),xRadius:203,yRadius:203)
  NSGradient(starting:NSColor(red:0.04,green:0.09,blue:0.14,alpha:1),ending:NSColor(red:0.14,green:0.24,blue:0.33,alpha:1))!.draw(in:path,angle:65)
  for (i,h) in [112,272,500,306,158,364,140].enumerated(){
   (i>4 ? NSColor(red:1,green:0.76,blue:0.58,alpha:1):NSColor(red:0.49,green:0.91,blue:0.8,alpha:1)).setFill()
   NSBezierPath(roundedRect:NSRect(x:208+i*90,y:512-h/2,width:68,height:h),xRadius:34,yRadius:34).fill()
  }
  NSGraphicsContext.restoreGraphicsState()
  try bitmap.representation(using:.png,properties:[:])!.write(to:dir.appendingPathComponent("icon_\(size)x\(size)\(scale==1 ? "":"@2x").png"))
 }
}
