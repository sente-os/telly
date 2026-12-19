(* The speaker beside the volume, and its green: MediaPlayer's. *)

module Drawing = Guitype.Drawing
module Color = Guitype.Color

let black : Drawing.color = Rgb Color.black
let ink : Drawing.color = Mixed (Panel, black, 0.6)

(* Of MediaPlayer's volume. *)
let green = Color.rgb ~red:116 ~green:224 ~blue:0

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
