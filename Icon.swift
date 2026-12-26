import Foundation
import CoreGraphics
import ImageIO
let rgb=CGColorSpaceCreateDeviceRGB()
func tint(_ r:CGFloat,_ g:CGFloat,_ b:CGFloat)->CGColor{CGColor(red:r,green:g,blue:b,alpha:1)}
var icons=Data()
func word(_ size:Int)->Data {var x=UInt32(size).bigEndian;return withUnsafeBytes(of:&x){Data($0)}}
for (type,n) in [("icp4",16),("icp5",32),("icp6",64),("ic07",128),("ic08",256),("ic09",512),("ic10",1024)] {
    let g=CGContext(data:nil,width:n,height:n,bitsPerComponent:8,bytesPerRow:n*4,space:rgb,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
    g.scaleBy(x:CGFloat(n)/100,y:CGFloat(n)/100)
    g.addPath(CGPath(roundedRect:CGRect(x:7,y:7,width:86,height:86),cornerWidth:21,cornerHeight:21,transform:nil))
    g.clip()
    let colors=[tint(0.01,0.23,0.32),tint(0.02,0.72,0.65)] as CFArray
    g.drawLinearGradient(CGGradient(colorsSpace:rgb,colors:colors,locations:nil)!,start:CGPoint(x:80,y:7),end:CGPoint(x:24,y:93),options:[.drawsBeforeStartLocation,.drawsAfterEndLocation])
    g.setLineCap(.round)
    g.setStrokeColor(tint(1,1,1))
    g.setLineWidth(5)
    for k in [0.0,Double.pi] {
        for radius in [17.0,28.0] {
            g.addArc(center:CGPoint(x:50,y:56),radius:radius,startAngle:k-0.76,endAngle:k+0.76,clockwise:false)
            g.strokePath()
        }
    }
    g.move(to:CGPoint(x:50,y:51));g.addLine(to:CGPoint(x:50,y:25));g.strokePath()
    g.setFillColor(tint(1,0.87,0.44))
    g.fillEllipse(in:CGRect(x:42,y:48,width:16,height:16))
    let data=NSMutableData()
    let dest=CGImageDestinationCreateWithData(data,"public.png" as CFString,1,nil)!
    CGImageDestinationAddImage(dest,g.makeImage()!,nil)
    precondition(CGImageDestinationFinalize(dest))
    icons+=Data(type.utf8)+word(data.length+8)+(data as Data)
}
try (Data("icns".utf8)+word(icons.count+8)+icons).write(to:URL(fileURLWithPath:"Scout.icns"))
