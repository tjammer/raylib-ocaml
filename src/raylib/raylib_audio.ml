include Raylib_c_audio.Raylib_audio_generated.Functions
open Ctypes

(* Raylib borrows the input until unload_music_stream. Use address as key *)
let user_data = Hashtbl.create 8
let user_data_mtx = Mutex.create ()

let with_lock f =
  Mutex.lock user_data_mtx;
  Fun.protect ~finally:(fun () -> Mutex.unlock user_data_mtx) f

let key music = raw_address_of_ptr @@ Raylib_types.Music.ctx_data music

let load_music_stream_from_memory file_type data size =
  let input = coerce string (ptr (const uchar)) data in
  let music = load_music_stream_from_memory file_type input size in
  let key = key music in
  if not (Nativeint.(equal zero key)) then
    with_lock (fun () -> Hashtbl.replace user_data (key) input);
  music

let unload_music_stream music =
  (* Take the buffer out before C can free and reuse the context address,
     but keep a local reference through native teardown. *)
  let key = key music in
  let input =
    with_lock (fun () ->
        let input = Hashtbl.find_opt user_data key in
        Hashtbl.remove user_data key;
        input)
  in
  unload_music_stream music;
  (* Should keep input alive until [unload_music_stream] is done *)
  ignore (Sys.opaque_identity input)
