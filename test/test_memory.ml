open Raylib

let wav () =
  let frames = 12000 in
  let data = Bytes.make (44 + (2 * frames)) '\000' in
  let tag offset text = Bytes.blit_string text 0 data offset 4 in
  let u16 = Bytes.set_uint16_le data in
  let u32 offset n = Bytes.set_int32_le data offset (Int32.of_int n) in
  tag 0 "RIFF";
  u32 4 (Bytes.length data - 8);
  tag 8 "WAVE";
  tag 12 "fmt ";
  u32 16 16;
  u16 20 1;
  u16 22 1;
  u32 24 48000;
  u32 28 96000;
  u16 32 2;
  u16 34 16;
  tag 36 "data";
  u32 40 (2 * frames);
  for i = 0 to frames - 1 do
    u16 (44 + (2 * i)) 16384
  done;
  Bytes.to_string data

let load_wav load =
  let data = wav () in
  let size = String.length data in
  (load ".wav" data size, size)

let reuse_input_memory size =
  Gc.full_major ();
  (* Give the allocator a chance to reuse the encoded input memory. *)
  let silence = String.make size '\000' in
  Array.init 64 (fun _ -> Ctypes.(coerce string (ptr char) silence))

let load_wave_mem () =
  let wave, size = load_wav load_wave_from_memory in
  if not (is_wave_valid wave) then (
    unload_wave wave;
    Alcotest.fail "WAV fixture did not load");
  let silent_buffers = reuse_input_memory size in
  (* A Wave has already decoded the input. Read its samples only after GC. *)
  let samples = load_wave_samples wave in
  let sample = Ctypes.(!@samples) in
  unload_wave_samples samples;
  unload_wave wave;
  let _keep_alive = Sys.opaque_identity silent_buffers in
  Alcotest.(check (float 0.))
    "wave still has the original PCM after GC" 0.5 sample

let load_music_mem () =
  init_audio_device ();
  if not (is_audio_device_ready ()) then Alcotest.fail "No audio device";
  let heard_samples = Atomic.make false in
  let observe buffer frames =
    if Unsigned.UInt.to_int frames > 0 then
      let sample = Ctypes.(!@(from_voidp float buffer)) in
      if sample > 0.1 then Atomic.set heard_samples true
  in
  let rec poll update attempts =
    if attempts > 0 && not (Atomic.get heard_samples) then (
      update ();
      Unix.sleepf 0.01;
      poll update (attempts - 1))
  in
  Raylib_callbacks.attach_audio_mixed_processor observe;

  (* Ensure our test actually works *)
  let wave, _ = load_wav load_wave_from_memory in
  let sound = load_sound_from_wave wave in
  unload_wave wave;
  play_sound sound;
  poll (fun () -> ()) 100;
  unload_sound sound;
  let heard_control = Atomic.exchange heard_samples false in
  let music, data_size = load_wav load_music_stream_from_memory in
  if not (is_music_valid music) then (
    unload_music_stream music;
    close_audio_device ();
    Alcotest.fail "WAV fixture did not load");
  let silent_buffers = reuse_input_memory data_size in
  play_music_stream music;
  poll (fun () -> update_music_stream music) 100;
  unload_music_stream music;
  close_audio_device ();
  let _keep_alive = Sys.opaque_identity (observe, silent_buffers) in
  Alcotest.(check bool) "control WAV produces samples" true heard_control;
  Alcotest.(check bool)
    "decoder still reads the original PCM after GC" true
    (Atomic.get heard_samples)

open Alcotest

let case str fn = test_case str `Quick fn

(* Run it *)
let () =
  run "Game"
    [
      ( "memory",
        [ case "load wave" load_wave_mem; case "load music" load_music_mem ] );
    ]
