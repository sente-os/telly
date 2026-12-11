let signature = "\137PNG\r\n\026\n"

let table =
  Array.init 256 (fun n ->
      let rec shifted c = function
        | 0 -> c
        | left ->
            shifted
              (if c land 1 = 1 then 0xedb88320 lxor (c lsr 1) else c lsr 1)
              (left - 1)
      in
      shifted n 8)

let checksum file ~from ~length =
  let c = ref 0xffffffff in
  for i = from to from + length - 1 do
    c := table.(!c lxor Char.code file.[i] land 0xff) lxor (!c lsr 8)
  done;
  !c lxor 0xffffffff

(* A chunk is its length, its name, what it holds, and a checksum of the last
   two. *)
let sound file =
  let size = String.length file in
  let number at = Int32.to_int (String.get_int32_be file at) land 0xffffffff in
  let rec chunks at =
    at + 12 <= size
    &&
    let length = number at in
    let next = at + 12 + length in
    next <= size
    && checksum file ~from:(at + 4) ~length:(length + 4) = number (next - 4)
    && (String.equal (String.sub file (at + 4) 4) "IEND" || chunks next)
  in
  (not (String.starts_with ~prefix:signature file))
  || chunks (String.length signature)
