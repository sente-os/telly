(** What two lists call the same channel, though they spell it their own ways.
*)

val key : string -> string
(** A name without what its spelling adds: in small Latin letters, with no
    accents, spaces, signs, words in brackets, or how fine its picture is. [""]
    when nothing is left. *)

val id_key : string -> string
(** {!key} of a channel's identifier, as [BBC.One.HD.uk], without its country.
*)

val country : string -> string option
(** The country of an identifier, two small letters: [uk] of [BBC.One.HD.uk]. *)
