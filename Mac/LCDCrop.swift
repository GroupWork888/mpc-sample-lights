import AppKit
import CoreVideo

// The stock LCD has a thin full-width progress bar at the top.
// Look for its leading edge against black, independently of the viewer chrome.
enum LCDCrop {
    static func detect(_ buffer:CVPixelBuffer) -> CGRect? {
        guard CVPixelBufferGetPixelFormatType(buffer)==kCVPixelFormatType_32BGRA,
              CVPixelBufferLockBaseAddress(buffer,.readOnly)==kCVReturnSuccess else{return nil}
        defer{CVPixelBufferUnlockBaseAddress(buffer,.readOnly)}
        guard let p=CVPixelBufferGetBaseAddress(buffer)?.assumingMemoryBound(to:UInt8.self) else{return nil}
        let width=CVPixelBufferGetWidth(buffer), height=CVPixelBufferGetHeight(buffer)
        let stride=CVPixelBufferGetBytesPerRow(buffer)
        return locate(width,height){x,y in
            let n=y*stride+4*x
            return max(p[n],p[n+1],p[n+2])>24
        }
    }
    static func locate(_ w:Int,_ h:Int,_ on:(Int,Int)->Bool)->CGRect? {
        guard w>=160,h>=120 else{return nil}
        // ScreenCaptureKit can put a resized window in a larger black buffer.
        // Probe several columns so left-aligned and centered frames both work.
        for y in 0..<(h-112) {
            for q in [4,2,6,1,3,5,7] {
                let x=w*q/8
                guard on(x,y), y==0 || !on(x,y-1) else{continue}
                var l=x,r=x+1
                while l>0 && on(l-1,y){l-=1}
                while r<w && on(r,y){r+=1}
                let length=r-l
                guard length>=160, y+length*3/4<=h+1 else{continue}
                let thickness=max(2,length/80)
                func count(_ row:Int)->Int {
                    guard row>=0 && row<h else{return 0}
                    return (1...24).reduce(0){$0+(on(l+length*$1/25,row) ? 1 : 0)}
                }
                guard count(y-2)<3, count(y+max(1,thickness/2))>=22,
                      count(y+thickness*2)<15 else{continue}
                // Ignore illustrated bars within content or menu rows.
                guard (l<3 || !on(l-3,y+1)), (r+3>=w || !on(r+3,y+1)) else{continue}
                let rect=CGRect(x:l,y:y,width:length,height:min(h-y,Int((Double(length)*0.75).rounded())))
                return rect
            }
        }
        return nil
    }
    static func check(){
        for (w,h,x,y,width) in [(960,680,320,246,320),(1192,1548,0,379,1192),(960,680,140,202,470),(1280,720,100,140,640),(320,240,0,0,320)]{
            let got=locate(w,h){i,j in
                if y>100 && j>=12 && j<60 {return i>6 && i<w-6}
                return i>=x && i<x+width && j>=y && j<y+max(2,width/80)
            }
            precondition(got?.minX==CGFloat(x) && got?.minY==CGFloat(y) && got?.width==CGFloat(width))
        }
        precondition(locate(960,680){_,_ in false}==nil)
        precondition(locate(960,680){_,_ in true}==nil)
        print("LCD geometry checks passed")
    }
}
