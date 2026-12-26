// Zero-dependency QCOW2 v2/v3 -> sparse APFS RAW unpacker with a pure-Rust
// RFC 1951 raw DEFLATE decompressor (stored, fixed Huffman, dynamic Huffman).
use std::{
    fs::{File, OpenOptions},
    io::{Read, Seek, SeekFrom},
    os::unix::fs::FileExt,
    path::Path,
};

struct BitReader<'a> {
    data: &'a [u8],
    pos: usize,
    bit_buf: u64,
    bit_count: u32,
}

impl<'a> BitReader<'a> {
    fn new(data: &'a [u8]) -> Self {
        Self {
            data,
            pos: 0,
            bit_buf: 0,
            bit_count: 0,
        }
    }

    fn ensure(&mut self, n: u32) -> Result<(), String> {
        while self.bit_count < n {
            if self.pos >= self.data.len() {
                return Err("Unexpected end of DEFLATE stream.".into());
            }
            self.bit_buf |= u64::from(self.data[self.pos]) << self.bit_count;
            self.pos += 1;
            self.bit_count += 8;
        }
        Ok(())
    }

    fn read_bits(&mut self, n: u32) -> Result<u32, String> {
        if n == 0 {
            return Ok(0);
        }
        self.ensure(n)?;
        let mask = (1u64 << n) - 1;
        let val = (self.bit_buf & mask) as u32;
        self.bit_buf >>= n;
        self.bit_count -= n;
        Ok(val)
    }

    fn read_bit(&mut self) -> Result<u32, String> {
        self.read_bits(1)
    }

    fn align_byte(&mut self) {
        let drop = self.bit_count & 7;
        self.bit_buf >>= drop;
        self.bit_count -= drop;
    }

    fn read_bytes(&mut self, len: usize) -> Result<Vec<u8>, String> {
        self.align_byte();
        let mut out = Vec::with_capacity(len);
        while self.bit_count >= 8 && out.len() < len {
            out.push((self.bit_buf & 0xff) as u8);
            self.bit_buf >>= 8;
            self.bit_count -= 8;
        }
        let rem = len - out.len();
        if self.pos + rem > self.data.len() {
            return Err("Unexpected end of stored DEFLATE block.".into());
        }
        out.extend_from_slice(&self.data[self.pos..self.pos + rem]);
        self.pos += rem;
        Ok(out)
    }
}

struct HuffmanTable {
    counts: [u16; 16],
    symbols: Vec<u16>,
    max_len: usize,
}

impl HuffmanTable {
    fn from_lengths(lengths: &[u8]) -> Result<Self, String> {
        let mut counts = [0u16; 16];
        let mut max_len = 0usize;
        for &l in lengths {
            if l > 15 {
                return Err("Huffman code length exceeds 15 bits.".into());
            }
            if l > 0 {
                counts[l as usize] += 1;
                max_len = max_len.max(l as usize);
            }
        }
        if max_len == 0 {
            return Ok(Self {
                counts,
                symbols: Vec::new(),
                max_len: 0,
            });
        }
        let mut offsets = [0usize; 16];
        let mut total = 0usize;
        for i in 1..=15 {
            offsets[i] = total;
            total += counts[i] as usize;
        }
        let mut symbols = vec![0u16; total];
        for (sym, &l) in lengths.iter().enumerate() {
            if l > 0 {
                let idx = offsets[l as usize];
                symbols[idx] = sym as u16;
                offsets[l as usize] += 1;
            }
        }
        Ok(Self {
            counts,
            symbols,
            max_len,
        })
    }

    fn decode(&self, br: &mut BitReader<'_>) -> Result<u16, String> {
        let mut code = 0i32;
        let mut first = 0i32;
        let mut index = 0usize;
        for len in 1..=self.max_len {
            code |= br.read_bit()? as i32;
            let count = i32::from(self.counts[len]);
            if code - count < first {
                return Ok(self.symbols[index + (code - first) as usize]);
            }
            index += count as usize;
            first = (first + count) << 1;
            code <<= 1;
        }
        Err("Invalid Huffman code in DEFLATE stream.".into())
    }
}

const LEN_BASE: [u16; 29] = [
    3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131,
    163, 195, 227, 258,
];
const LEN_EXTRA: [u8; 29] = [
    0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0,
];
const DIST_BASE: [u16; 30] = [
    1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537,
    2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577,
];
const DIST_EXTRA: [u8; 30] = [
    0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13,
    13,
];
const CL_ORDER: [usize; 19] = [
    16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15,
];

fn fixed_tables() -> (HuffmanTable, HuffmanTable) {
    let mut lit_len = [0u8; 288];
    lit_len[..144].fill(8);
    lit_len[144..256].fill(9);
    lit_len[256..280].fill(7);
    lit_len[280..288].fill(8);
    let dist = [5u8; 32];
    (
        HuffmanTable::from_lengths(&lit_len).unwrap(),
        HuffmanTable::from_lengths(&dist).unwrap(),
    )
}

fn dynamic_tables(br: &mut BitReader<'_>) -> Result<(HuffmanTable, HuffmanTable), String> {
    let hlit = br.read_bits(5)? as usize + 257;
    let hdist = br.read_bits(5)? as usize + 1;
    let hclen = br.read_bits(4)? as usize + 4;
    if hlit > 286 || hdist > 30 {
        return Err("Invalid dynamic Huffman header counts.".into());
    }
    let mut cl_lengths = [0u8; 19];
    for i in 0..hclen {
        cl_lengths[CL_ORDER[i]] = br.read_bits(3)? as u8;
    }
    let cl_table = HuffmanTable::from_lengths(&cl_lengths)?;
    let total = hlit + hdist;
    let mut lengths = Vec::with_capacity(total);
    while lengths.len() < total {
        let sym = cl_table.decode(br)?;
        match sym {
            0..=15 => lengths.push(sym as u8),
            16 => {
                let prev = *lengths
                    .last()
                    .ok_or("Invalid repeat code in dynamic Huffman table.")?;
                let repeat = br.read_bits(2)? as usize + 3;
                if lengths.len() + repeat > total {
                    return Err("Huffman length repeat overflow.".into());
                }
                lengths.resize(lengths.len() + repeat, prev);
            }
            17 => {
                let repeat = br.read_bits(3)? as usize + 3;
                if lengths.len() + repeat > total {
                    return Err("Huffman zero repeat overflow.".into());
                }
                lengths.resize(lengths.len() + repeat, 0);
            }
            18 => {
                let repeat = br.read_bits(7)? as usize + 11;
                if lengths.len() + repeat > total {
                    return Err("Huffman zero repeat overflow.".into());
                }
                lengths.resize(lengths.len() + repeat, 0);
            }
            _ => return Err("Unexpected code-length symbol.".into()),
        }
    }
    Ok((
        HuffmanTable::from_lengths(&lengths[..hlit])?,
        HuffmanTable::from_lengths(&lengths[hlit..])?,
    ))
}

/// Decompresses a raw RFC 1951 DEFLATE stream (no zlib/gzip header), bounding output to `max_out`.
pub fn inflate_raw(input: &[u8], max_out: usize) -> Result<Vec<u8>, String> {
    let mut br = BitReader::new(input);
    let mut out = Vec::new();
    loop {
        let bfinal = br.read_bit()?;
        let btype = br.read_bits(2)?;
        match btype {
            0 => {
                let hdr = br.read_bytes(4)?;
                let len = u16::from_le_bytes([hdr[0], hdr[1]]) as usize;
                let nlen = u16::from_le_bytes([hdr[2], hdr[3]]);
                if (len as u16) != !nlen {
                    return Err("Stored DEFLATE block length check failed.".into());
                }
                if out.len() + len > max_out {
                    return Err("DEFLATE output exceeds cluster limit.".into());
                }
                let block = br.read_bytes(len)?;
                out.extend_from_slice(&block);
            }
            1 | 2 => {
                let (lit_table, dist_table) = if btype == 1 {
                    fixed_tables()
                } else {
                    dynamic_tables(&mut br)?
                };
                loop {
                    let sym = lit_table.decode(&mut br)? as usize;
                    if sym < 256 {
                        if out.len() >= max_out {
                            return Err("DEFLATE output exceeds cluster limit.".into());
                        }
                        out.push(sym as u8);
                    } else if sym == 256 {
                        break;
                    } else if sym <= 285 {
                        let li = sym - 257;
                        let length = usize::from(LEN_BASE[li])
                            + br.read_bits(u32::from(LEN_EXTRA[li]))? as usize;
                        let di = dist_table.decode(&mut br)? as usize;
                        if di >= 30 {
                            return Err("Invalid DEFLATE distance symbol.".into());
                        }
                        let dist = usize::from(DIST_BASE[di])
                            + br.read_bits(u32::from(DIST_EXTRA[di]))? as usize;
                        if dist == 0 || dist > out.len() {
                            return Err("Invalid DEFLATE back-reference distance.".into());
                        }
                        if out.len() + length > max_out {
                            return Err("DEFLATE output exceeds cluster limit.".into());
                        }
                        for _ in 0..length {
                            let b = out[out.len() - dist];
                            out.push(b);
                        }
                    } else {
                        return Err("Invalid DEFLATE literal/length symbol.".into());
                    }
                }
            }
            _ => return Err("Reserved DEFLATE block type encountered.".into()),
        }
        if bfinal == 1 {
            break;
        }
    }
    Ok(out)
}

/// Unpacks a QCOW2 v2/v3 image (uncompressed and DEFLATE-compressed clusters) directly into a
/// sparse APFS RAW disk image without invoking `limactl` or `qemu-img`.
pub fn unpack_qcow2_to_raw(
    src: &Path,
    dst: &Path,
    min_size_gib: Option<u64>,
) -> Result<u64, String> {
    let mut in_file = File::open(src).map_err(|e| format!("Cannot open QCOW2 image: {e}"))?;
    let file_len = in_file.metadata().map_err(|e| e.to_string())?.len();
    let mut hdr = [0u8; 72];
    if file_len < 72 {
        return Err("File is too small to be a QCOW2 image.".into());
    }
    in_file.read_exact(&mut hdr).map_err(|e| e.to_string())?;
    if &hdr[0..4] != b"QFI\xfb" {
        return Err("Not a valid QCOW2 image (missing QFI magic).".into());
    }
    let version = u32::from_be_bytes(hdr[4..8].try_into().unwrap());
    if version != 2 && version != 3 {
        return Err(format!("Unsupported QCOW2 version {version}."));
    }
    let cluster_bits = u32::from_be_bytes(hdr[20..24].try_into().unwrap());
    if !(9..=21).contains(&cluster_bits) {
        return Err(format!("Unsupported QCOW2 cluster_bits {cluster_bits}."));
    }
    let cluster_size = 1u64 << cluster_bits;
    let virtual_size = u64::from_be_bytes(hdr[24..32].try_into().unwrap());
    let l1_size = u32::from_be_bytes(hdr[36..40].try_into().unwrap()) as usize;
    let l1_table_offset = u64::from_be_bytes(hdr[40..48].try_into().unwrap());
    if l1_table_offset + (l1_size as u64) * 8 > file_len {
        return Err("QCOW2 L1 table extends past end of file.".into());
    }

    let min_bytes = min_size_gib
        .unwrap_or(0)
        .checked_mul(1024 * 1024 * 1024)
        .ok_or("Disk size overflow.")?;
    let final_size = virtual_size.max(min_bytes);

    let out_file = OpenOptions::new()
        .create(true)
        .write(true)
        .truncate(true)
        .open(dst)
        .map_err(|e| format!("Cannot create raw disk image: {e}"))?;
    out_file
        .set_len(final_size)
        .map_err(|e| format!("Cannot allocate sparse raw disk: {e}"))?;

    // Read L1 table
    let mut l1_raw = vec![0u8; l1_size * 8];
    in_file
        .seek(SeekFrom::Start(l1_table_offset))
        .map_err(|e| e.to_string())?;
    in_file.read_exact(&mut l1_raw).map_err(|e| e.to_string())?;

    let l2_entries = (cluster_size / 8) as usize;
    let mut l2_raw = vec![0u8; l2_entries * 8];
    let mut cluster_buf = vec![0u8; cluster_size as usize];

    const O_COMPRESSED: u64 = 1u64 << 62;
    const L1_L2_OFFSET_MASK: u64 = 0x00ff_ffff_ffff_fe00;
    let x = 62u32.saturating_sub(cluster_bits.saturating_sub(8));
    let c_offset_mask = (1u64 << x) - 1;
    let c_sectors_mask = (1u64 << (62 - x)) - 1;

    for l1_idx in 0..l1_size {
        let l1_entry = u64::from_be_bytes(l1_raw[l1_idx * 8..(l1_idx + 1) * 8].try_into().unwrap());
        let l2_offset = l1_entry & L1_L2_OFFSET_MASK;
        if l2_offset == 0 {
            continue;
        }
        if l2_offset + (l2_entries as u64) * 8 > file_len {
            return Err("QCOW2 L2 table extends past end of file.".into());
        }
        in_file
            .seek(SeekFrom::Start(l2_offset))
            .map_err(|e| e.to_string())?;
        in_file.read_exact(&mut l2_raw).map_err(|e| e.to_string())?;

        for l2_idx in 0..l2_entries {
            let l2_entry =
                u64::from_be_bytes(l2_raw[l2_idx * 8..(l2_idx + 1) * 8].try_into().unwrap());
            if l2_entry == 0 {
                continue;
            }
            let guest_off = ((l1_idx * l2_entries + l2_idx) as u64) * cluster_size;
            if guest_off >= virtual_size {
                break;
            }
            let write_len = (virtual_size - guest_off).min(cluster_size) as usize;

            if (l2_entry & O_COMPRESSED) != 0 {
                let coffset = l2_entry & c_offset_mask;
                let nb_sectors = ((l2_entry >> x) & c_sectors_mask) + 1;
                let max_bytes = (nb_sectors * 512).saturating_sub(coffset & 511);
                let avail = file_len.saturating_sub(coffset);
                let read_len = max_bytes.min(avail) as usize;
                let mut comp = vec![0u8; read_len];
                in_file
                    .read_exact_at(&mut comp, coffset)
                    .map_err(|e| format!("Cannot read compressed cluster: {e}"))?;
                let inflated = inflate_raw(&comp, cluster_size as usize)?;
                let slice = &inflated[..inflated.len().min(write_len)];
                if slice.iter().any(|&b| b != 0) {
                    out_file
                        .write_all_at(slice, guest_off)
                        .map_err(|e| format!("Cannot write raw cluster: {e}"))?;
                }
            } else {
                // Skip explicit zero-flagged clusters to preserve APFS sparseness.
                if (l2_entry & 1) != 0 {
                    continue;
                }
                let host_off = l2_entry & L1_L2_OFFSET_MASK;
                if host_off == 0 || host_off + cluster_size > file_len {
                    continue;
                }
                in_file
                    .read_exact_at(&mut cluster_buf, host_off)
                    .map_err(|e| format!("Cannot read uncompressed cluster: {e}"))?;
                let slice = &cluster_buf[..write_len];
                if slice.iter().any(|&b| b != 0) {
                    out_file
                        .write_all_at(slice, guest_off)
                        .map_err(|e| format!("Cannot write raw cluster: {e}"))?;
                }
            }
        }
    }

    Ok(final_size)
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::fs;

    #[test]
    fn inflates_stored_and_fixed_huffman_deflate() {
        // 1. Stored block (BFINAL=1, BTYPE=00) encoding "hello"
        let stored = [0x01, 0x05, 0x00, 0xfa, 0xff, b'h', b'e', b'l', b'l', b'o'];
        assert_eq!(inflate_raw(&stored, 64).unwrap(), b"hello");

        // 2. Fixed Huffman (BFINAL=1, BTYPE=01) encoding "Hello, world!"
        // Standard raw DEFLATE bytes (verified with zlib.compressobj(wbits=-15))
        let fixed = [
            0xf3, 0x48, 0xcd, 0xc9, 0xc9, 0xd7, 0x51, 0x28, 0xcf, 0x2f, 0xca, 0x49, 0x51, 0x04,
            0x00,
        ];
        assert_eq!(inflate_raw(&fixed, 64).unwrap(), b"Hello, world!");
    }

    #[test]
    fn unpacks_synthetic_qcow2_uncompressed_and_compressed_clusters() {
        let dir = std::env::temp_dir().join(format!("macsl-qcow2-{}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        fs::create_dir_all(&dir).unwrap();

        let cluster_bits: u32 = 12; // 4096-byte clusters for compact test image
        let cluster_size = 1usize << cluster_bits;
        let virtual_size = (cluster_size * 3) as u64; // 3 clusters: uncompressed, zero/hole, compressed

        // File layout (4096-byte clusters):
        //   0: QCOW2 v3 header
        //   1: L1 table (1 entry -> L2 at cluster 2)
        //   2: L2 table (3 entries)
        //   3: Cluster 0 uncompressed data
        //   4: Cluster 2 compressed data (raw DEFLATE stored block for 16 bytes + zeros)
        let mut img = vec![0u8; cluster_size * 5];

        // Header
        img[0..4].copy_from_slice(b"QFI\xfb");
        img[4..8].copy_from_slice(&3u32.to_be_bytes());
        img[20..24].copy_from_slice(&cluster_bits.to_be_bytes());
        img[24..32].copy_from_slice(&virtual_size.to_be_bytes());
        img[36..40].copy_from_slice(&1u32.to_be_bytes()); // l1_size = 1
        img[40..48].copy_from_slice(&(cluster_size as u64).to_be_bytes()); // l1_table_offset

        // L1[0] -> L2 table at cluster 2
        let l2_off = (cluster_size * 2) as u64;
        img[cluster_size..cluster_size + 8].copy_from_slice(&l2_off.to_be_bytes());

        // L2[0] -> uncompressed cluster 3
        let c0_off = (cluster_size * 3) as u64;
        img[cluster_size * 2..cluster_size * 2 + 8].copy_from_slice(&c0_off.to_be_bytes());

        // L2[1] -> explicit zero cluster (bit 0 = 1)
        img[cluster_size * 2 + 8..cluster_size * 2 + 16].copy_from_slice(&1u64.to_be_bytes());

        // L2[2] -> compressed cluster at offset 4*cluster_size
        let c2_off = (cluster_size * 4) as u64;
        let x = 62u32 - (cluster_bits - 8);
        let comp_entry = (1u64 << 62) | c2_off; // nb_sectors = 1 (512 bytes)
        assert_eq!(comp_entry & ((1u64 << x) - 1), c2_off);
        img[cluster_size * 2 + 16..cluster_size * 2 + 24]
            .copy_from_slice(&comp_entry.to_be_bytes());

        // Cluster 0 payload
        let msg0 = b"MAC-SL-RAW-CLUSTER-0";
        img[cluster_size * 3..cluster_size * 3 + msg0.len()].copy_from_slice(msg0);

        // Cluster 2 compressed payload (raw DEFLATE fixed Huffman for "MAC-SL-COMPRESSED")
        let mut comp = vec![0x01u8];
        let payload = b"MAC-SL-COMPRESSED!";
        let len = payload.len() as u16;
        comp.extend_from_slice(&len.to_le_bytes());
        comp.extend_from_slice(&(!len).to_le_bytes());
        comp.extend_from_slice(payload);
        img[cluster_size * 4..cluster_size * 4 + comp.len()].copy_from_slice(&comp);

        let src = dir.join("test.qcow2");
        let dst = dir.join("disk.raw");
        fs::write(&src, &img).unwrap();

        let out_size = unpack_qcow2_to_raw(&src, &dst, None).unwrap();
        assert_eq!(out_size, virtual_size);

        let raw = fs::read(&dst).unwrap();
        assert_eq!(&raw[..msg0.len()], msg0);
        // Cluster 1 remains all zeros (sparse hole)
        assert!(raw[cluster_size..cluster_size * 2].iter().all(|&b| b == 0));
        // Cluster 2 matches decompressed payload
        assert_eq!(
            &raw[cluster_size * 2..cluster_size * 2 + payload.len()],
            payload
        );

        let _ = fs::remove_dir_all(&dir);
    }
}
