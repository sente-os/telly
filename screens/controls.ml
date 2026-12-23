(* The speaker beside the volume, and its green: MediaPlayer's. *)

module Drawing = Guitype.Drawing
module Color = Guitype.Color

let black : Drawing.color = Rgb Color.black
let ink : Drawing.color = Mixed (Panel, black, 0.6)

(* Of MediaPlayer's volume. *)
let green = Color.rgb ~red:116 ~green:224 ~blue:0
