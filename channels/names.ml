(* Ukraine's official romanization, and Russian's letters besides. *)
let cyrillic =
  [|
    "a"; "b"; "v"; "h"; "d"; "e"; "zh"; "z"; "y"; "i"; "k"; "l"; "m"; "n";
    "o"; "p"; "r"; "s"; "t"; "u"; "f"; "kh"; "ts"; "ch"; "sh"; "shch"; "";
    "y"; ""; "e"; "iu"; "ia"; "e"; "e"; ""; ""; "ie"; "s"; "i"; "i";
  |]
[@@ocamlformat "disable"]

(* Of U+00C0 to U+017F, the letters that are Latin's with an accent. *)
let accented =
  "aaaaaaaceeeeiiiidnooooo.ouuuuytsaaaaaaaceeeeiiiidnooooo.ouuuuytyaaaaaaccccccccddddeeeeeeeeeegggggggghhhhiiiiiiiiiiiijjkkkllllllllllnnnnnnnnnoooooooorrrrrrssssssssttttttuuuuuuuuuuuuwwyyyzzzzzzs"

let latin code =
  let at = code - 0xc0 in
  if at < String.length accented && accented.[at] <> '.' then
    Some (String.make 1 accented.[at])
  else None

let small code = if code >= 0x410 && code <= 0x42f then code + 32 else code

let letter u =
  let code = Uchar.to_int u in
  if code < 0x80 then
    match Char.lowercase_ascii (Char.chr code) with
    | ('a' .. 'z' | '0' .. '9') as c -> Some (String.make 1 c)
    | '+' -> Some "plus"
    | _ -> None
  else if code >= 0xc0 && code < 0x180 then latin code
  else if code >= 0x400 && code < 0x460 then
    match code with
    | 0x404 | 0x454 -> Some "ie"
    | 0x406 | 0x456 | 0x407 | 0x457 -> Some "i"
    | 0x401 | 0x451 -> Some "e"
    | _ ->
        let at = small code - 0x430 in
        if at >= 0 && at < 32 then Some cyrillic.(at) else None
  else if code = 0x490 || code = 0x491 then Some "g"
  else if code < 0x300 || (code >= 0x2000 && code < 0x2e80) then None
  else
    let b = Buffer.create 4 in
    Buffer.add_utf_8_uchar b u;
    Some (Buffer.contents b)

let is_fineness = function
  | "hd" | "sd" | "fhd" | "uhd" | "4k" -> true
  | _ -> false

let key name =
  let words = ref [] and word = Buffer.create 16 in
  let ends () =
    let text = Buffer.contents word in
    Buffer.clear word;
    if not (String.equal text "" || is_fineness text) then
      words := text :: !words
  in
  let rec read at depth =
    if at < String.length name then
      let decoded = String.get_utf_8_uchar name at in
      let u = Uchar.utf_decode_uchar decoded in
      let next = at + Uchar.utf_decode_length decoded in
      match Uchar.to_int u with
      | 0x28 | 0x5b ->
          ends ();
          read next (depth + 1)
      | 0x29 | 0x5d -> read next (Int.max 0 (depth - 1))
      | _ when depth > 0 -> read next depth
      | 0x27 | 0x2019 | 0x2bc -> read next depth
      | _ ->
          (match letter u with
          | Some letter -> Buffer.add_string word letter
          | None -> ends ());
          read next depth
  in
  read 0 0;
  ends ();
  let joined = String.concat "" (List.rev !words) in
  (* As one word: "SkyNewsHD". *)
  if String.length joined > 4 && String.ends_with ~suffix:"hd" joined then
    String.sub joined 0 (String.length joined - 2)
  else joined

(* Before its country, and that. *)
let split id =
  let id =
    match String.index_opt id '@' with
    | Some at -> String.sub id 0 at
    | None -> id
  in
  let length = String.length id in
  let is_letter c =
    match Char.lowercase_ascii c with 'a' .. 'z' -> true | _ -> false
  in
  if
    length > 3
    && id.[length - 3] = '.'
    && is_letter id.[length - 2]
    && is_letter id.[length - 1]
  then
    ( String.sub id 0 (length - 3),
      Some (String.lowercase_ascii (String.sub id (length - 2) 2)) )
  else (id, None)

let id_key id = key (fst (split id))
let country id = snd (split id)
