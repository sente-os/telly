module Drawing = Guitype.Drawing

(* A line broken where it is too long, between words. *)
let lines ~within ~size text =
  let fits line = Float.compare (Drawing.text_width ~size line) within <= 0 in
  let rec go line found = function
    | [] -> List.rev (line :: found)
    | word :: words ->
        let longer = if String.equal line "" then word else line ^ " " ^ word in
        if fits longer || String.equal line "" then go longer found words
        else go word (line :: found) words
  in
  go "" [] (String.split_on_char ' ' text)

let one_line text =
  String.trim (String.map (function '\n' | '\r' | '\t' -> ' ' | c -> c) text)

(* A tip's lines, which are not measured: a letter is taken for a column. *)
let wrapped ~columns text =
  let letters word =
    String.fold_left
      (fun n c -> if Char.code c land 0xc0 = 0x80 then n else n + 1)
      0 word
  in
  let last, _, lines =
    List.fold_left
      (fun (line, taken, lines) word ->
        let n = letters word in
        if taken = 0 then (word, n, lines)
        else if taken + 1 + n <= columns then
          (line ^ " " ^ word, taken + 1 + n, lines)
        else (word, n, line :: lines))
      ("", 0, [])
      (String.split_on_char ' ' text)
  in
  List.rev (last :: lines)
