function out = jpegFrames(file, i, what)
%JPEGFRAMES  Read Motion-JPEG frames directly from a video file, for videos
%VideoReader cannot decode (e.g. recovered Matrox recordings, where MATLAB
%reads only frame 1). Every frame is a complete JPEG image starting with the
%bytes FF D8 FF, which cannot occur inside JPEG image data.
%   n = jpegFrames(file)      number of frames (JPEG images) in the file
%   f = jpegFrames(file, i)   frame i as an RGB uint8 image
%   b = jpegFrames(file, i, 'bytes')  the JPEG bytes of frame i (no decoding)
%   p = jpegFrames(file, 'positions') byte offsets of all frames (0-based)
%The positions of the frames are found once per file (one pass through it)
%and kept for later calls.
    persistent cache
    if isempty(cache), cache = containers.Map(); end
    if isKey(cache, file)
        pos = cache(file);
    else
        pos = indexFile(file); cache(file) = pos;
    end
    if nargin < 2, out = numel(pos); return; end
    if ischar(i) && strcmpi(i, 'positions'), out = pos; return; end
    if i < 1 || i > numel(pos)
        error('jpegFrames:range', 'Frame %d not in %s (%d frames)', i, file, numel(pos));
    end
    fid = fopen(file, 'r');
    fseek(fid, pos(i), 'bof');
    len = frameLen(pos, i);
    b = fread(fid, len, '*uint8')'; fclose(fid);
    e = strfind(char(b), char([255 217]));             % end of image (FF D9): drop the AVI bytes after it
    if ~isempty(e), b = b(1:e(end) + 1); end
    if nargin > 2 && strcmpi(what, 'bytes'), out = b; return; end
    tmp = [tempname '.jpg'];
    fid = fopen(tmp, 'w'); fwrite(fid, b, 'uint8'); fclose(fid);
    try
        out = imread(tmp);
    catch err
        delete(tmp); rethrow(err);
    end
    delete(tmp);
    if size(out, 3) == 1, out = repmat(out, [1 1 3]); end
end


function pos = indexFile(file)
    fid = fopen(file, 'r');
    if fid < 0, error('jpegFrames:open', 'Cannot open %s', file); end
    chunk = 64e6; pos = {}; tail = uint8([]); base = 0;   % base = file position of buf(1)
    while true
        c = fread(fid, chunk, '*uint8')';
        if isempty(c), break; end
        buf = [tail, c];
        p = strfind(char(buf), char([255 216 255]));
        pos{end + 1} = base + p(:) - 1;                       %#ok<AGROW> 0-based offsets
        base = base + numel(buf) - min(2, numel(buf));
        tail = buf(max(1, end - 1):end);
        if numel(c) < chunk, break; end
    end
    fclose(fid);
    pos = vertcat(pos{:});
    if isempty(pos), pos = zeros(0, 1); end
end


function len = frameLen(pos, i)
% bytes to read for frame i: up to the next frame, but never more than
% 4x the typical frame (a damaged file can hold GB of zeros after a frame)
    cap = 4 * median(diff(pos(1:min(end, 1001))));
    if isempty(cap) || ~isfinite(cap), cap = 20e6; end
    cap = max(cap, 1e6);
    if i < numel(pos), len = min(pos(i + 1) - pos(i), cap); else, len = cap; end
end
