let signature = "\x1f\x8b"
let piece = 0x10000

exception Too_long

(* More than any schedule, and less than a file made to fill the memory. *)
let most = 1_000_000_000

let unpack file f =
  if not (String.starts_with ~prefix:signature file) then Ok (f file)
  else
    let input = De.bigstring_create piece
    and output = De.bigstring_create piece in
    let place = ref 0 and unpacked = ref 0 in
    let refill buffer =
      let length = Int.min piece (String.length file - !place) in
      for i = 0 to length - 1 do
        Bigarray.Array1.set buffer i file.[!place + i]
      done;
      place := !place + length;
      length
    in
    let flush buffer length =
      unpacked := !unpacked + length;
      if !unpacked > most then raise_notrace Too_long;
      f (String.init length (Bigarray.Array1.get buffer))
    in
    match Gz.Higher.uncompress ~refill ~flush input output with
    | Ok (_ : Gz.Higher.metadata) -> Ok ()
    | Error (`Msg why) -> Error (`Gzip why)
    | exception Too_long -> Error (`Gzip "it is too long")
