(** A broadcast as it comes, bytes put in by a {!Line} and read by a {!Player}.
*)

type t

val with_ : (t -> 'a) -> 'a
(** Stopped at the end. *)

val append : t -> string -> bool
(** Puts more in, once there is room; false if no more is wanted. Only within
    {!filling}. *)

val filling : t -> (unit -> 'a) -> 'a
(** Whatever puts more in: cancelled, it stops the feed, for which {!append} may
    be waiting. *)

val finish : t -> unit
(** There is no more. *)

val stop : t -> unit
(** Nothing more of it is wanted. *)
