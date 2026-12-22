function n = videoFrames(file)
%VIDEOFRAMES  Number of frames that can really be read from a video.
%   Some AVI headers promise more frames than the file holds (e.g. a
%   recording that stopped abruptly); reading past the real end fails with
%   "No more frames available". This checks the last frame and, if needed,
%   finds the last readable one. Results are cached per file.
%   Motion-JPEG files that VideoReader cannot decode (recovered Matrox
%   recordings: only frame 1 readable) are counted directly (jpegFrames);
%   readFrameSafe then reads their frames the same way.
    persistent cache
    if isempty(cache), cache = containers.Map(); end
    if isKey(cache, file), n = cache(file); return; end
    try
        v = VideoReader(file);
        n = aviInfo(file);                      % from the header: fast, even for multi-GB files
        if isnan(n)
            try, n = v.NumFrames; catch, n = round(v.Duration * v.FrameRate); end
        end
    catch
        n = jpegCount(file);
        if n == 0, error('videoFrames:open', 'Cannot open %s', file); end
        fprintf('  note: %s cannot be opened by VideoReader: %d frames read directly as JPEG images\n', file, n);
        cache(file) = n; return
    end
    if ~canRead(v, n)
        lo = 0; hi = n;                         % lo readable (or 0), hi not
        while hi - lo > 1
            m = floor((lo + hi) / 2);
            if canRead(v, m), lo = m; else, hi = m; end
        end
        nJ = 0;
        if lo <= 1, nJ = jpegCount(file); end
        if nJ > 1
            fprintf('  note: VideoReader cannot decode the frames of %s: its %d frames are read directly as JPEG images\n', file, nJ);
            n = nJ;
        else
            fprintf('  note: %s holds %d readable frames (its header says %d)\n', file, lo, n);
            n = lo;
        end
    end
    cache(file) = n;
end


function ok = canRead(v, i)
    ok = false;
    if i < 1, return; end
    try
        read(v, i); ok = true;
    catch
    end
end


function n = jpegCount(file)
    try, n = jpegFrames(file); catch, n = 0; end
end
