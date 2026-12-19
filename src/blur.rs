use std::{fs, io, path::Path};

// Three box filters approximate a Gaussian. Clamp samples at the image edges.
fn filter_line(
    src: &[u8],
    dst: &mut [u8],
    start: usize,
    step: usize,
    len: usize,
    radius: usize,
    fraction: u32,
) {
    let mut sum = [0u32; 3];
    let width = 2 * radius + 1;
    let divisor = width as u32 * 25 + 2 * fraction;
    for offset in 0..width {
        let pixel = start + offset.saturating_sub(radius).min(len - 1) * step;
        for c in 0..3 {
            sum[c] += src[pixel + c] as u32;
        }
    }
    for i in 0..len {
        let pos = start + i * step;
        let leave = start + i.saturating_sub(radius) * step;
        let enter = start + (i + radius + 1).min(len - 1) * step;
        for c in 0..3 {
            let outer_left = start + i.saturating_sub(radius + 1) * step;
            let edges = src[outer_left + c] as u32 + src[enter + c] as u32;
            dst[pos + c] = ((25 * sum[c] + fraction * edges + divisor / 2) / divisor) as u8;
            sum[c] = sum[c] - src[leave + c] as u32 + src[enter + c] as u32;
        }
    }
}

pub fn apply(path: &Path, percent: u8) -> io::Result<()> {
    let mut bmp = fs::read(path)?;
    filter(&mut bmp, percent)?;
    fs::write(path, bmp)
}
pub fn filter(bmp: &mut [u8], percent: u8) -> io::Result<()> {
    let invalid = || {
        io::Error::new(
            io::ErrorKind::InvalidData,
            super::tr(
                "Ожидалось 24-битное изображение RGB.",
                "Expected a 24-bit RGB bitmap.",
            ),
        )
    };
    if bmp.len() < 54 || &bmp[..2] != b"BM" || bmp[28..30] != [24, 0] || bmp[30..34] != [0; 4] {
        return Err(invalid());
    }
    let field = |i| u32::from_le_bytes(bmp[i..i + 4].try_into().unwrap()) as usize;
    let (offset, w, h) = (field(10), field(18), field(22));
    let stride = (3 * w + 3) & !3;
    if w == 0
        || h == 0
        || offset < 54
        || stride
            .checked_mul(h)
            .filter(|n| *n <= bmp.len().saturating_sub(offset))
            .is_none()
    {
        return Err(invalid());
    }
    let pixels = &mut bmp[offset..offset + stride * h];
    let mut scratch = vec![0; pixels.len()];
    let reference_radius = ((w.max(h) as f64 * 10.0 / 1920.0).round() as usize).max(1);
    // 25% reproduces the original blur. Fractional edge weights allow fine adjustment.
    let scaled = reference_radius * usize::from(percent);
    let radius = scaled / 25;
    let fraction = (scaled % 25) as u32;
    for _ in 0..3 {
        for y in 0..h {
            filter_line(pixels, &mut scratch, y * stride, 3, w, radius, fraction);
        }
        for x in 0..w {
            filter_line(&scratch, pixels, x * 3, stride, h, radius, fraction);
        }
    }
    Ok(())
}
