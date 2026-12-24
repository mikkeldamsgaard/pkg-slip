import test
import bytes
import writer
import reader

import ..src.slip show SlipReader SlipWriter
import ..src.constants

test_incomplete:
  buffer := bytes.Buffer

  slip_writer := SlipWriter (writer.Writer buffer)
  slip_writer.send #[1,3,5]
  slip_writer.send #[2,4,6]

  slip_reader := SlipReader (bytes.Reader buffer.bytes[1..])

  test.expect_equals #[2,4,6] slip_reader.receive
  test.expect_null (print slip_reader.receive)

test_incomplete_on_boundary:
  buffer := bytes.Buffer

  slip_writer := SlipWriter (writer.Writer buffer)
  slip_writer.send #[1]
  slip_writer.send #[2]

  slip_reader := SlipReader (bytes.Reader buffer.bytes[2..])

  test.expect_equals #[2] slip_reader.receive
  test.expect_null (print slip_reader.receive)

test_only_delimeter:
  buffer := bytes.Buffer

  slip_writer := SlipWriter (writer.Writer buffer)
  slip_writer.send #[]

  slip_reader := SlipReader (bytes.Reader buffer.bytes[1..])

  test.expect_null (print slip_reader.receive)

test_empty:
  buffer := bytes.Buffer

  slip_writer := SlipWriter (writer.Writer buffer)
  slip_writer.send #[]

  slip_reader := SlipReader (bytes.Reader buffer.bytes)
  test.expect_null slip_reader.receive

test_out_of_band:
  buffer := bytes.Buffer
  buffer_writer := writer.Writer buffer
  slip_writer := SlipWriter (writer.Writer buffer)
  slip_writer.send #['x']
  buffer_writer.write #['y']
  slip_writer.send #['z']

  slip_reader := SlipReader (bytes.Reader buffer.bytes)
  test.expect_equals #['x'] slip_reader.receive
  test.expect_equals #['z'] slip_reader.receive

class ListReader implements reader.Reader:
  bufs/List
  index/int := 0
  constructor .bufs:

  read -> ByteArray?:
    if index < bufs.size:
      print "Returning chunk $index, size: $(bufs[index].size): $bufs[index]"
      return bufs[index++]
    else:
      return null

test_broken_up_reads:
  set_random_seed "seed"

  buf := ByteArray 8192
  8192.repeat: buf[it] = random 256

  buffer := bytes.Buffer
  buffer_writer := writer.Writer buffer
  slip_writer := SlipWriter (writer.Writer buffer)
  slip_writer.send buf
  encoded_buffer := buffer.bytes
  bufs/List := List
  List.chunk_up 0 encoded_buffer.size 1000 : | from to size |
     bufs.add encoded_buffer[from..to]

  list_reader := ListReader bufs

  slip_reader := SlipReader list_reader
  received_buf := slip_reader.receive

  test.expect_equals buf received_buf

class ChunkWriter:
  bufs/List := List
  write buf/ByteArray -> int:
    if buf.size > 100:
      bufs.add buf[0..100]
      return 100
    else:
      bufs.add buf[0..buf.size]
      return buf.size

test_broken_up_writes:
  set_random_seed "seed"

  buf := ByteArray 8192
  8192.repeat: buf[it] = random 256

  chunk_writer := ChunkWriter
  slip_writer := SlipWriter (writer.Writer chunk_writer)
  slip_writer.send buf

  list_reader := ListReader chunk_writer.bufs
  slip_reader := SlipReader list_reader
  received := slip_reader.receive

  test.expect_equals buf received


test_wrong_escape:
  // A lost byte after an escape must not affect the messages that follow.
  [#[SLIP_DELIMETER_, 1, SLIP_ESCAPE_, 2, SLIP_DELIMETER_],
   #[SLIP_DELIMETER_, 1, SLIP_ESCAPE_, SLIP_DELIMETER_]].do: | broken/ByteArray |
    buffer := bytes.Buffer
    buffer.write broken
    slip_writer := SlipWriter (writer.Writer buffer)
    slip_writer.send #[1, 2]
    slip_writer.send #[3, 4]

    all := buffer.bytes
    byte_by_byte := List all.size: all[it..it + 1]
    [[all], byte_by_byte].do: | chunks/List |
      slip_reader := SlipReader (ListReader chunks)
      e := catch: slip_reader.receive
      test.expect_equals true (e.starts_with "Byte encoding error")
      test.expect_equals #[1, 2] slip_reader.receive
      test.expect_equals #[3, 4] slip_reader.receive
      test.expect_null slip_reader.receive
