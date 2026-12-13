(* The channels, each a row of its logo, its name, and a star that makes it a
   favorite. Only the rows on the screen are drawn. *)

module R = Guitype.Reactive
module Drawing = Guitype.Drawing
module Canvas = Guitype.Canvas
module Color = Guitype.Color
module Playlist = Channels.Playlist

type press = Row of Playlist.channel | Star of Playlist.channel

let row em = Float.round (em *. 3.25)

let same (a : Playlist.channel) (b : Playlist.channel) =
  String.equal a.address b.address && String.equal a.name b.name

let star ~(center : Drawing.point) ~radius =
  Drawing.polygon
    (List.init 10 (fun i : Drawing.point ->
         let angle = Float.of_int i *. Float.pi /. 5. in
         let reach = if i land 1 = 0 then radius else radius *. 0.42 in
         {
           x = center.x +. (reach *. Float.sin angle);
           y = center.y -. (reach *. Float.cos angle);
         }))

let gold : Drawing.color = Rgb (Color.rgb ~red:0xe8 ~green:0xa3 ~blue:0x17)

(* Logos are made for dark pages and for light ones alike. *)
let plate : Drawing.color = Rgb (Color.rgb ~red:0x62 ~green:0x6b ~blue:0x7a)

let letter name =
  let is_start c = Char.code c land 0xc0 <> 0x80 in
  let rec stop at =
    if at < String.length name && not (is_start name.[at]) then stop (at + 1)
    else at
  in
  if String.equal name "" then "" else String.sub name 0 (stop 1)

let draw_logo ~em ~logo ~(size : Drawing.size) (tile : Drawing.rect)
    (c : Playlist.channel) =
  let background =
    Drawing.fill plate (Drawing.rounded ~radius:(em *. 0.3) tile)
  in
  let inside = Float.round (em *. 0.25) in
  let inner : Drawing.rect =
    {
      left = tile.left +. inside;
      top = tile.top +. inside;
      right = tile.right -. inside;
      bottom = tile.bottom -. inside;
    }
  in
  match Option.bind (logo c) (fun file -> size.read file) with
  | Some picture ->
      [ background; Drawing.picture picture (Drawing.fitted picture inner) ]
  | None ->
      [
        background;
        Drawing.text ~align:Center ~bold:true
          (Rgb (Color.rgb ~red:0xff ~green:0xff ~blue:0xff))
          ~size:(em *. 1.1)
          {
            x = (tile.left +. tile.right) /. 2.;
            y = (tile.top +. tile.bottom) /. 2.;
          }
          (letter c.name);
      ]

type look = {
  selected : bool;
  watched : bool;
  favorite : bool;
  hovered : bool;
  detail : string; (* Under its name. *)
}

let draw_row ~em ~look ~logo ~size ~top (c : Playlist.channel) =
  let { Drawing.width; _ } = size in
  let bottom = top +. row em in
  let frame : Drawing.rect = { left = 0.; top; right = width +. 1.; bottom } in
  let center = (top +. bottom) /. 2. in
  let ink : Drawing.color =
    if look.selected then Selected_text else Document_text
  in
  let under : Drawing.color = if look.selected then Selected else Document in
  let muted : Drawing.color = Mixed (ink, under, 0.4) in
  let margin = Float.round (em *. 0.6) in
  let tile : Drawing.rect =
    let tall = Float.round (em *. 2.3) in
    let top = Float.round (center -. (tall /. 2.)) in
    {
      left = margin;
      top;
      right = margin +. Float.round (em *. 3.6);
      bottom = top +. tall;
    }
  in
  let star_center : Drawing.point =
    { x = width -. margin -. (em *. 0.7); y = Float.round center }
  in
  let star_path = star ~center:star_center ~radius:(em *. 0.62) in
  let text_left = tile.right +. margin in
  let within = Float.max 0. (star_center.x -. (em *. 1.2) -. text_left) in
  let has_detail = not (String.equal look.detail "") in
  let name_y = if has_detail then center -. (em *. 0.62) else center in
  (if look.selected then [ Drawing.fill Selected (Drawing.rounded frame) ]
   else if look.hovered then
     [
       Drawing.fill
         (Mixed (Document, Document_text, 0.06))
         (Drawing.rounded frame);
     ]
   else [])
  @ draw_logo ~em ~logo ~size tile c
  @ [
      Drawing.text ~bold:look.watched ~within ink ~size:em
        { x = text_left; y = name_y }
        c.name;
    ]
  @ (if has_detail then
       [
         Drawing.text ~within muted ~size:(em *. 0.9)
           { x = text_left; y = center +. (em *. 0.68) }
           look.detail;
       ]
     else [])
  @ (if look.favorite then [ Drawing.fill gold star_path ]
     else if look.hovered || look.selected then
       [ Drawing.stroke muted ~width:(Float.max 1. (em /. 12.)) star_path ]
     else [])
  @ [
      Drawing.area frame (Row c);
      Drawing.area { frame with left = star_center.x -. em } (Star c);
    ]

(* How far from what is seen it is drawn, so that a scroll shows no gap. *)
let beyond = 12

let make ~channels ~selected ~watched ~favorite ~detail ~logo ~on_select
    ~on_watch ~on_star ?(on_space = ignore) () =
  R.untrack @@ fun () ->
  let hovered, set_hovered =
    R.create_signal ~equals:(Option.equal same) (None : Playlist.channel option)
  in
  let rows =
    R.create_memo ~equals:( == ) (fun () -> Array.of_list (R.get channels))
  in
  let place () =
    Option.bind (R.get selected) (fun c ->
        Array.find_index (same c) (R.get rows))
  in
  let go by =
    let last = Array.length (R.get rows) - 1 in
    if last >= 0 then
      let at =
        match place () with
        | Some at -> at + by
        | None -> if by > 0 then 0 else last
      in
      on_select (R.get rows).(Int.max 0 (Int.min last at))
  in
  let draw ({ em; seen; _ } as size : Drawing.size) =
    let rows = R.get rows in
    let seen = seen () in
    let tall = row em in
    let first = Int.max 0 (Float.to_int (seen.top /. tall) - beyond) in
    let last =
      Int.min
        (Array.length rows - 1)
        (Float.to_int (Float.max 0. seen.bottom /. tall) + beyond)
    in
    let is value c = Option.fold ~none:false ~some:(same c) value in
    let selected = R.get selected and watched = R.get watched in
    let hovered = R.get hovered and detail = R.get detail in
    let favorite = R.get favorite in
    List.concat
      (List.init
         (Int.max 0 (last - first + 1))
         (fun i ->
           let i = first + i in
           let c = rows.(i) in
           let look =
             {
               selected = is selected c;
               watched = is watched c;
               favorite = favorite c;
               hovered = is hovered c;
               detail = detail c;
             }
           in
           draw_row ~em ~look ~logo ~size ~top:(Float.of_int i *. tall) c))
  in
  let visible ({ em; width; _ } : Drawing.size) =
    Option.map
      (fun at : Drawing.rect ->
        let top = Float.of_int at *. row em in
        { left = 0.; top; right = width; bottom = top +. row em })
      (place ())
  in
  Canvas.make ~width:(Const 18.)
    ~height:
      (Const
         (fun ({ em; _ } : Drawing.size) ->
           Float.of_int (Array.length (R.get rows)) *. row em /. em))
    ~draw:(Const draw) ~visible:(Const visible)
    ~on_press:(function
      | Row c ->
          on_select c;
          on_watch c
      | Star c -> on_star c)
    ~on_hover:(fun over ->
      R.set set_hovered (Option.map (function Row c | Star c -> c) over))
    ~tip:(function
      | Row _ -> ""
      | Star c ->
          if R.get favorite c then "Remove from favorites"
          else "Add to favorites")
    ~on_key:(function
      | Up -> go (-1)
      | Down -> go 1
      | Page_up -> go (-8)
      | Page_down -> go 8
      | Home -> go (-Array.length (R.get rows))
      | End -> go (Array.length (R.get rows))
      | Enter -> Option.iter on_watch (R.get selected)
      | Char ' ' -> on_space ()
      | Left | Right | Escape | Backspace | Delete | Char _ | Command _ -> ())
    ()
