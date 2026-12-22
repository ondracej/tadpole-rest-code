function [f, used] = readFrameSafe(file, i)
%READFRAMESAFE  Read frame i of a video; if that frame cannot be read
%(damaged or missing frames, often near the end of a recording that
%stopped abruptly), use the nearest readable frame within 60 frames,
%earlier ones first. used = the frame actually read.
%Videos that VideoReader cannot decode beyond the first frame (recovered
%Matrox recordings) are read directly as Motion-JPEG (jpegFrames).
    persistent jpegOnly
    if isempty(jpegOnly), jpegOnly = containers.Map(); end
    if isKey(jpegOnly, file)
        [f, used] = viaJpeg(file, i); return
    end
    try
        v = VideoReader(file);
        f = read(v, i); used = i;
        return
    catch first
    end
    % VideoReader failed: is it a Motion-JPEG file it cannot decode?
    try
        n = jpegFrames(file);
    catch
        n = 0;
    end
    if n > 1 && i <= n
        try
            [f, used] = viaJpeg(file, i); jpegOnly(file) = true;
            return
        catch
        end
    end
    for d = [-(1:60), 1:60]
        j = i + d;
        if j < 1, continue; end
        try
            f = read(v, j); used = j;
            return
        catch
        end
    end
    rethrow(first);
end


function [f, used] = viaJpeg(file, i)
    n = jpegFrames(file);
    for d = [0, -(1:60), 1:60]
        j = i + d;
        if j < 1 || j > n, continue; end
        try
            f = jpegFrames(file, j); used = j;
            return
        catch
        end
    end
    error('readFrameSafe:jpeg', 'No readable frame near %d in %s', i, file);
end
