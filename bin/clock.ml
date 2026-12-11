(* Times as they are said where the computer is. *)

let here () = Option.value (Ptime_clock.current_tz_offset_s ()) ~default:0

let time t =
  let _date, ((hour, minute, _second), _offset) =
    Ptime.to_date_time ~tz_offset_s:(here ()) t
  in
  Printf.sprintf "%02d:%02d" hour minute

let day t =
  let weekday =
    match Ptime.weekday ~tz_offset_s:(here ()) t with
    | `Mon -> "Monday"
    | `Tue -> "Tuesday"
    | `Wed -> "Wednesday"
    | `Thu -> "Thursday"
    | `Fri -> "Friday"
    | `Sat -> "Saturday"
    | `Sun -> "Sunday"
  in
  let (_year, month, day), _time =
    Ptime.to_date_time ~tz_offset_s:(here ()) t
  in
  let month =
    match month with
    | 1 -> "January"
    | 2 -> "February"
    | 3 -> "March"
    | 4 -> "April"
    | 5 -> "May"
    | 6 -> "June"
    | 7 -> "July"
    | 8 -> "August"
    | 9 -> "September"
    | 10 -> "October"
    | 11 -> "November"
    | _ -> "December"
  in
  Printf.sprintf "%s %d %s" weekday day month

let half_hour = 1800

(* The half hour that it is in. *)
let floor t =
  let past =
    let seconds = Float.to_int (Ptime.to_float_s t) in
    seconds mod half_hour
  in
  let t = Ptime.truncate ~frac_s:0 t in
  Option.value (Ptime.sub_span t (Ptime.Span.of_int_s past)) ~default:t

let later t seconds =
  Option.value (Ptime.add_span t (Ptime.Span.of_int_s seconds)) ~default:t

let midnight t =
  let date, _time = Ptime.to_date_time ~tz_offset_s:(here ()) t in
  Option.value (Ptime.of_date ~tz_offset_s:(here ()) date) ~default:t
