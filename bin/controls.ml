(* The buttons under the picture: Haiku's, with the symbols of its
   MediaPlayer. *)

module Drawing = Guitype.Drawing
module Color = Guitype.Color

type button = Previous | Toggle | Next

let same a b =
  match (a, b) with
  | Previous, Previous | Toggle, Toggle | Next, Next -> true
  | (Previous | Toggle | Next), (Previous | Toggle | Next) -> false

let buttons = [ Previous; Toggle; Next ]
let width = 10.5
let height = 1.9
let black : Drawing.color = Rgb (Color.rgb ~red:0 ~green:0 ~blue:0)
let ink : Drawing.color = Mixed (Panel, black, 0.6)

(* Of MediaPlayer's volume. *)
let green = Color.rgb ~red:116 ~green:224 ~blue:0

let polygon points =
  Drawing.polygon (List.map (fun (x, y) : Drawing.point -> { x; y }) points)

let symbol ~on ~tall ~x ~y button =
  let half = tall /. 2. in
  let pointing x ~forward =
    let tip = if forward then half else -.half in
    Drawing.fill ink
      (polygon [ (x -. tip, y -. half); (x +. tip, y); (x -. tip, y +. half) ])
  in
  let bar x width =
    Drawing.fill ink
      (Drawing.rounded
         { left = x; top = y -. half; right = x +. width; bottom = y +. half })
  in
  let thin = Float.round (tall /. 6.) in
  match button with
  | Previous ->
      [
        bar (x -. tall -. thin) thin;
        pointing (x -. half) ~forward:false;
        pointing (x +. half) ~forward:false;
      ]
  | Next ->
      [
        pointing (x -. half) ~forward:true;
        pointing (x +. half) ~forward:true;
        bar (x +. tall) thin;
      ]
  | Toggle ->
      if on then [ bar (x -. half) tall ] else [ pointing x ~forward:true ]

let draw ~on ~pressed ({ width; height; em; _ } : Drawing.size) =
  let tall = Float.round (em *. 0.75) and bottom = Float.round height in
  let last = List.length buttons - 1 in
  let edge i =
    Float.round (width *. Float.of_int i /. Float.of_int (last + 1))
  in
  List.mapi
    (fun i button ->
      let left = edge i in
      let right = if i = last then width else edge (i + 1) -. 1. in
      let frame : Drawing.rect = { left; top = 0.; right; bottom } in
      let joined : Drawing.joined =
        match button with Previous -> Right | Toggle -> Both | Next -> Left
      in
      let pressed = Option.equal same pressed (Some button) in
      Drawing.button ~pressed ~joined frame
      :: symbol ~on ~tall
           ~x:(Float.round ((left +. right) /. 2.))
           ~y:(Float.round (bottom /. 2.))
           button
      @ [ Drawing.area frame button ])
    buttons
  |> List.concat

let speaker ~volume ({ left; top; right; bottom } : Drawing.rect) =
  let at (x, y) : Drawing.point =
    { x = left +. (x *. (right -. left)); y = top +. (y *. (bottom -. top)) }
  in
  let line points : Drawing.path =
    match List.map at points with
    | [] -> []
    | first :: rest ->
        Drawing.Move_to first :: List.map (fun p -> Drawing.Line_to p) rest
  in
  let cone =
    Drawing.polygon
      (List.map at
         [
           (0.06, 0.36);
           (0.22, 0.36);
           (0.46, 0.14);
           (0.46, 0.86);
           (0.22, 0.64);
           (0.06, 0.64);
         ])
  in
  let near = line [ (0.6, 0.34); (0.744, 0.5); (0.6, 0.66) ] in
  let far = line [ (0.72, 0.2); (0.94, 0.5); (0.72, 0.8) ] in
  let waves =
    if Float.compare volume 0. <= 0 then
      line [ (0.6, 0.36); (0.9, 0.64) ] @ line [ (0.9, 0.36); (0.6, 0.64) ]
    else if Float.compare volume 0.5 < 0 then near
    else near @ far
  in
  [ Drawing.fill ink cone; Drawing.stroke ink ~width:1.3 waves ]
