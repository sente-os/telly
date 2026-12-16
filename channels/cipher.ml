module Cbc = Mirage_crypto.AES.CBC

type t = {
  key : Cbc.key;
  mutable vector : string;
  mutable left : string; (* enciphered, from nothing to a whole block *)
}

let block = 16

let create ~key ~vector =
  if String.length key = block && String.length vector = block then
    Some { key = Cbc.of_secret key; vector; left = "" }
  else None

let decipher t text =
  let plain = Cbc.decrypt ~key:t.key ~iv:t.vector text in
  t.vector <- Cbc.next_iv ~iv:t.vector text;
  plain

(* The last block is kept back, as only the end says that it is the last. *)
let add t more =
  let all = t.left ^ more in
  let whole = Int.max 0 ((String.length all - 1) / block * block) in
  t.left <- String.sub all whole (String.length all - whole);
  if whole = 0 then "" else decipher t (String.sub all 0 whole)

let finish t =
  if String.length t.left <> block then ""
  else
    let last = decipher t t.left in
    let padding = Char.code last.[block - 1] in
    if
      padding >= 1 && padding <= block
      && String.for_all
           (Char.equal last.[block - 1])
           (String.sub last (block - padding) padding)
    then String.sub last 0 (block - padding)
    else ""
