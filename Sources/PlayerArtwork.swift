import SwiftUI
import UIKit

// The two layout slots stay in place, keeping buttons and gesture targets stationary.
@MainActor final class CoverSlot:UIView {
    let picture=UIImageView()
    private var request:Task<Void,Never>?
    private var source:URL?
    private var token=UUID()

    override init(frame:CGRect){
        super.init(frame:frame)
        picture.contentMode = .scaleAspectFill
        picture.clipsToBounds=true
        picture.layer.cornerCurve = .continuous
        picture.backgroundColor = .systemIndigo
        addSubview(picture)
    }
    required init?(coder:NSCoder){return nil}
    override func layoutSubviews(){
        super.layoutSubviews()
        guard picture.superview === self else{return}
        picture.frame=bounds
        picture.layer.cornerRadius=min(18,bounds.width*0.14)
    }
    func display(_ url:URL?,small:Bool){
        guard url != source else{return}
        source=url
        request?.cancel()
        let key=UUID()
        token=key
        picture.image=nil
        guard let url else{return}
        request=Task{[weak self] in
            if !small,let preview=await Covers.shared.preview(url),self?.token==key,!Task.isCancelled {
                self?.picture.image=preview
            }
            guard let image=await Covers.shared.image(url,small:small),self?.token==key,!Task.isCancelled else{return}
            self?.picture.image=image
        }
    }
    func cancel(){request?.cancel()}
}

@MainActor final class CoverFlight {
    weak var mini:CoverSlot?
    weak var full:CoverSlot?
    private weak var startSlot:CoverSlot?
    private weak var endSlot:CoverSlot?
    private var floating:UIImageView?
    private var start=CGRect.zero
    private var end=CGRect.zero

    func begin(sheet:UIView,offset:Double){
        guard floating==nil,let mini,let full,let container=sheet.superview,
              let window=container.window,mini.window === window,full.window === window,
              full.picture.superview === full,mini.bounds.width>0,full.bounds.width>0 else{return}
        let small=mini.convert(mini.bounds,to:container)
        let large=full.convert(full.bounds,to:sheet)
        guard small.intersects(container.bounds),sheet.bounds.contains(large) else{return}
        start=small
        end=large
        startSlot=mini
        endSlot=full
        // Reuse the already decoded image. No snapshots, layout measurements or I/O while moving.
        let image=full.picture
        floating=image
        if image.image==nil {image.image=mini.picture.image}
        mini.picture.isHidden=true
        container.addSubview(image)
        image.bounds=CGRect(origin:.zero,size:large.size)
        place(offset:offset,height:sheet.bounds.height)
    }

    func place(offset:Double,height:Double){
        guard let image=floating else{return}
        let rect=PlayerPan.artworkRect(mini:start,full:end,offset:offset,height:height)
        let scale=rect.width/end.width
        image.center=CGPoint(x:rect.midX,y:rect.midY)
        image.transform=CGAffineTransform(scaleX:scale,y:scale)
        image.layer.cornerRadius=min(18,rect.width*0.14)/scale
    }

    func finish(){
        guard let image=floating else{return}
        UIView.performWithoutAnimation {
            image.removeFromSuperview()
            image.transform = .identity
            if let slot=endSlot {
                slot.addSubview(image)
                image.frame=slot.bounds
                image.layer.cornerRadius=min(18,slot.bounds.width*0.14)
            }
            startSlot?.picture.isHidden=false
        }
        floating=nil
        startSlot=nil
        endSlot=nil
    }
}

struct PlayerArtwork:UIViewRepresentable {
    let motion:PlayerMotion
    let url:URL?
    let small:Bool
    func makeUIView(context:Context)->CoverSlot {
        let slot=CoverSlot(frame:.zero)
        if small {motion.artwork.mini=slot} else {motion.artwork.full=slot}
        return slot
    }
    func updateUIView(_ slot:CoverSlot,context:Context){
        slot.display(url,small:small)
    }
    static func dismantleUIView(_ slot:CoverSlot,coordinator:()){
        slot.cancel()
    }
}
