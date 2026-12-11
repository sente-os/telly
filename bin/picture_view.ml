(* The television's picture, black around it, and what is said in its place
   when there is none. *)

module R = Guitype.Reactive
module Drawing = Guitype.Drawing
module Canvas = Guitype.Canvas
module Color = Guitype.Color

type shown =
  | Picture of Guitype.Picture.t
  | Words of { title : string; detail : string }

let black = Guitype.Picture.make ~width:1 ~height:1 "\000\000\000\255"
let white : Drawing.color = Rgb (Color.rgb ~red:0xf2 ~green:0xf2 ~blue:0xf2)
let grey : Drawing.color = Rgb (Color.rgb ~red:0x9a ~green:0x9a ~blue:0x9a)

let fitted ~width ~height picture : Drawing.rect =
  let across = Float.of_int (Guitype.Picture.width picture)
  and down = Float.of_int (Guitype.Picture.height picture) in
  let scale = Float.min (width /. across) (height /. down) in
  let w = Float.round (across *. scale) and h = Float.round (down *. scale) in
  let left = Float.round ((width -. w) /. 2.)
  and top = Float.round ((height -. h) /. 2.) in
  { left; top; right = left +. w; bottom = top +. h }

let draw shown ({ width; height; em; _ } : Drawing.size) =
  let whole : Drawing.rect =
    { left = 0.; top = 0.; right = width +. 1.; bottom = height +. 1. }
  in
  let content =
    match shown with
    | Picture picture ->
        [
          Drawing.pixels picture
            (fitted ~width:(width +. 1.) ~height:(height +. 1.) picture);
        ]
    | Words { title; detail } ->
        let within = Float.min (width -. (2. *. em)) (34. *. em) in
        let size = em *. 1.5 in
        let detail =
          if String.equal detail "" then []
          else Text.lines ~within ~size:em detail
        in
        let step = em *. 1.5 in
        let tall =
          (size *. 1.4) +. (step *. Float.of_int (List.length detail))
        in
        let top = (height -. tall) /. 2. in
        let x = Float.round (width /. 2.) in
        Drawing.text ~align:Center ~bold:true ~within white ~size
          { x; y = top +. (size *. 0.7) }
          title
        :: List.mapi
             (fun i line ->
               Drawing.text ~align:Center ~within grey ~size:em
                 {
                   x;
                   y = top +. (size *. 1.4) +. (step *. (Float.of_int i +. 0.5));
                 }
                 line)
             detail
  in
  (Drawing.pixels black whole :: content) @ [ Drawing.area whole () ]

let make ~shown ~on_double_press ?on_key () =
  Canvas.make ~width:(Const 24.)
    ~height:(Const (fun _size -> 13.5))
    ~grows:(Const Canvas.Both)
    ~draw:(Derived (fun () -> draw (R.get shown)))
    ~on_double_press ?on_key ()
