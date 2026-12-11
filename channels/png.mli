(** Whether a picture from the network is safe to have the system read. Haiku's
    reader of PNG pictures ends the program that asks it for a damaged one. *)

val sound : string -> bool
(** Whether a file is a PNG picture that came whole, each of its chunks as its
    checksum says; or is no PNG picture at all. *)
