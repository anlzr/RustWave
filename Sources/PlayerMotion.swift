import SwiftUI
import UIKit

@MainActor final class PlayerInteraction:ObservableObject {
    @Published var tracking=false
    @Published var expanded=false
}

// The sheet is one opaque layer. A drag never publishes per-frame changes to SwiftUI.
@MainActor final class PlayerMotion {
    let artwork=CoverFlight()
    weak var surface:UIView?
    private var targetOpen=false
    private var origin=0.0
    private var height=0.0
    private var animator:UIViewPropertyAnimator?
    private(set) var axis:PlayerPan.Axis?
    private var restingY:Double {targetOpen ? 0:height}

    func layout(_ view:UIView,open:Bool) {
        let first=surface !== view
        guard first || height != view.bounds.height else{return}
        artwork.finish()
        surface=view
        animator?.stopAnimation(true)
        animator=nil
        targetOpen=open
        height=view.bounds.height
        origin=restingY
        place(restingY)
    }

    private func place(_ y:Double){
        guard let surface else{return}
        surface.transform=CGAffineTransform(translationX:0,y:y)
        surface.layer.cornerRadius=PlayerPan.cornerRadius(lift:y)
        artwork.place(offset:y,height:height)
    }

    func drag(_ delta:CGSize,open:Bool,reduce:Bool) {
        guard let surface,height>0 else{return}
        if axis==nil {
            guard let direction=PlayerPan.axis(x:delta.width,y:delta.height) else{return}
            axis=direction
            if direction == .vertical {
                origin=Double(surface.layer.presentation()?.affineTransform().ty ?? surface.transform.ty)
                animator?.stopAnimation(true)
                animator=nil
                targetOpen=open
                if !reduce {artwork.begin(sheet:surface,offset:origin)}
            }
        }
        if axis == .vertical && !reduce {
            place(PlayerPan.offset(origin:origin,translation:delta.height,height:height))
        }
    }

    func destination(open:Bool,dy:CGFloat,velocity:CGFloat)->Bool {
        PlayerPan.destination(open:open,origin:origin,height:height,
                              translation:dy,predicted:dy+velocity*0.23)
    }

    func end(open:Bool,velocity:CGFloat,reduce:Bool){
        let vertical=axis == .vertical
        axis=nil
        if vertical {show(open,velocity:velocity,reduce:reduce,force:true)}
    }

    func show(_ open:Bool,velocity:CGFloat=0,reduce:Bool,force:Bool=false) {
        guard let surface,height>0,force || targetOpen != open else{return}
        if let animator {
            let y=surface.layer.presentation()?.affineTransform().ty ?? surface.transform.ty
            animator.stopAnimation(true)
            self.animator=nil
            place(y)
        }
        targetOpen=open
        let remaining=abs(surface.transform.ty-restingY)
        guard remaining>0.5,!reduce else{place(restingY);artwork.finish();return}
        artwork.begin(sheet:surface,offset:surface.transform.ty)
        let duration=min(0.30,max(0.12,remaining/max(2100,abs(velocity))))
        let endY=restingY
        let animation=UIViewPropertyAnimator(duration:duration,curve:.easeOut){[weak self] in
            self?.place(endY)
        }
        animation.addCompletion{[weak self] _ in
            self?.artwork.finish()
            self?.animator=nil
        }
        animator=animation
        animation.startAnimation()
    }
}

// SwiftUI handles controls and layout. UIKit only translates the containing view.
// Fix the child size while dragging so the safe areas and text never reflow.
@MainActor final class PlayerContainer: UIViewController {
    private let sheet=UIView()
    private let motion:PlayerMotion
    private let interaction:PlayerInteraction
    private let host:UIHostingController<AnyView>
    var sizing:LibrarySizing
    var edges:EdgeInsets

    init(motion:PlayerMotion,interaction:PlayerInteraction,content:AnyView,sizing:LibrarySizing,edges:EdgeInsets){
        self.motion=motion
        self.interaction=interaction
        self.sizing=sizing
        self.edges=edges
        host=UIHostingController(rootView:content)
        super.init(nibName:nil,bundle:nil)
    }
    required init?(coder:NSCoder){return nil}

    override func viewDidLoad(){
        super.viewDidLoad()
        view.backgroundColor = .clear
        view.clipsToBounds=true
        sheet.clipsToBounds=true
        sheet.layer.cornerCurve = .continuous
        sheet.backgroundColor = .black
        view.addSubview(sheet)
        host.safeAreaRegions=[]
        addChild(host)
        host.view.backgroundColor = .clear
        sheet.addSubview(host.view)
        host.didMove(toParent:self)
    }
    override func viewDidLayoutSubviews(){
        super.viewDidLayoutSubviews()
        guard sheet.bounds.size != view.bounds.size else{return}
        sheet.bounds=CGRect(origin:.zero,size:view.bounds.size)
        sheet.center=CGPoint(x:view.bounds.midX,y:view.bounds.midY)
        host.view.frame=sheet.bounds
        motion.layout(sheet,open:interaction.expanded)
    }
    func detachArtwork(){motion.artwork.finish()}
    func update(content:AnyView,sizing:LibrarySizing,edges:EdgeInsets){
        self.sizing=sizing
        self.edges=edges
        host.rootView=content
    }
}

struct PlayerPresenter:UIViewControllerRepresentable {
    let motion:PlayerMotion
    let player:Player
    let interaction:PlayerInteraction
    let sizing:LibrarySizing
    let edges:EdgeInsets

    private var content:AnyView {
        AnyView(PlayerSurface(motion:motion,edges:edges)
            .environmentObject(player).environmentObject(interaction)
            .environment(\.librarySizing,sizing))
    }
    func makeUIViewController(context:Context)->PlayerContainer{
        PlayerContainer(motion:motion,interaction:interaction,content:content,sizing:sizing,edges:edges)
    }
    static func dismantleUIViewController(_ controller:PlayerContainer,coordinator:()){
        controller.detachArtwork()
    }
    func updateUIViewController(_ controller:PlayerContainer,context:Context){
        if controller.edges != edges || controller.sizing != sizing {
            controller.update(content:content,sizing:sizing,edges:edges)
        }
    }
}

struct PlayerTouch:ViewModifier {
    @EnvironmentObject private var player:Player
    @EnvironmentObject private var interaction:PlayerInteraction
    @Environment(\.accessibilityReduceMotion) private var reduce
    let motion:PlayerMotion
    func body(content:Content)->some View {
        content.contentShape(Rectangle()).gesture(
            SheetPan(player:player,interaction:interaction,motion:motion,reduce:reduce))
    }
}

private struct SheetPan:UIGestureRecognizerRepresentable {
    let player:Player
    let interaction:PlayerInteraction
    let motion:PlayerMotion
    let reduce:Bool

    func makeUIGestureRecognizer(context:Context)->UIPanGestureRecognizer {
        let recognizer=UIPanGestureRecognizer()
        recognizer.maximumNumberOfTouches=1
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer:UIPanGestureRecognizer,context:Context){
        // Use the window as the reference: the sheet itself moves under the finger.
        let window=recognizer.view?.window
        let d=recognizer.translation(in:window)
        let velocity=recognizer.velocity(in:window)
        let translation=CGSize(width:d.x,height:d.y)
        switch recognizer.state {
        case .began,.changed:
            motion.drag(translation,open:interaction.expanded,reduce:reduce)
            if motion.axis == .vertical && !interaction.tracking {interaction.tracking=true}
        case .ended:
            motion.drag(translation,open:interaction.expanded,reduce:reduce)
            var open=interaction.expanded
            switch motion.axis {
            case .vertical:open=motion.destination(open:open,dy:d.y,velocity:velocity.y)
            case .horizontal:player.swipe(.horizontal(d.x))
            case nil:break
            }
            motion.end(open:open,velocity:velocity.y,reduce:reduce)
            if interaction.expanded != open {interaction.expanded=open}
            if interaction.tracking {interaction.tracking=false}
        case .cancelled,.failed:
            motion.end(open:interaction.expanded,velocity:0,reduce:reduce)
            if interaction.tracking {interaction.tracking=false}
        default:break
        }
    }
}
