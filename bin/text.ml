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
