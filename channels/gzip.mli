val unpack : string -> (string -> unit) -> (unit, [> `Gzip of string ]) result
(** What a gzip file holds, a piece at a time; a file that is none as it is. *)
