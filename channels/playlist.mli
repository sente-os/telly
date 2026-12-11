(** A list of channels, an M3U file as television providers write one. *)

type channel = {
  name : string;
  address : string;  (** Where it is watched. *)
  group : string;  (** [""] when the list says none. *)
  logo : string option;  (** Where its picture is. *)
  user_agent : string option;  (** What its server asks a player to be. *)
  referrer : string option;  (** What its server asks to be come from. *)
  id : string option;  (** What a schedule calls it. *)
  country : string option;  (** As its list says it; see {!val-country}. *)
}

val parse : string -> channel list
(** The channels of a list, in its order. What is not on the web, or is a page
    to be watched in a browser, as YouTube's are, is left out. *)

val country : channel -> string option
(** Where it is from, two small letters, the United Kingdom's [uk]. *)

val schedules : string -> string list
(** The addresses of the schedules a list names. *)

val groups : channel list -> (string * int) list
(** The groups, in the order they first appear, and how many each has. *)

val search : string -> channel list -> channel list
(** Those whose names have every word, in any case. *)
