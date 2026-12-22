function S = sleapPositions(h5Folder, keptFolder, videos, varargin)
%SLEAPPOSITIONS  SLEAP animal positions (no identities needed) on the frame
%axis of the ORIGINAL videos, for checking the tracking-free analysis.
%
%   S = sleapPositions(h5Folder, keptFolder, videos)
%   S = sleapPositions(h5Folder, '', videoFolder)      % no decimation
%
%   h5Folder    folder (searched recursively) with SLEAP analysis .h5 files
%               (File > Export Analysis HDF5, or sleap-convert --format
%               analysis). Each .h5 is matched to its original video through
%               the video path stored inside it ("..._001_edit.avi" ->
%               "..._001.avi"). Identities are not used: every instance in
%               a frame is just "an animal there", so untracked predictions
%               are fine, as long as the export keeps them (check the
%               'instances per frame' line this prints; it should be close
%               to the number of animals).
%   keptFolder  folder with the "<video>_kept.txt" logs from keptFrames.bat
%               (which original frame each SLEAP frame is, when the tracked
%               videos were decimated with mpdecimate). Give '' if SLEAP ran
%               on the original videos: then the .h5 must have exactly as
%               many frames as the video.
%   videos      the analysed videos (folder, file, pattern or list, as in the
%               sheet's 'videos' column),
%               in recording order. Videos without SLEAP data are allowed.
%
%   Options
%     'BodyNodes'   nodes averaged for the body position (default
%                   {'tectum','left eye','right eye','gut'}; tail nodes are
%                   left out). An instance needs at least one of them.
%     'MinScore'    instances with an instance score below this are dropped
%                   (default 0 = keep all)
%     'FilesPerSec' original video frame rate (default 10)
%
%   Output S: struct array, one element per analysed video
%     .video      video path
%     .has        true if SLEAP data were found
%     .kept       original frame number (1-based) of every SLEAP frame
%     .x, .y      SLEAP frames x instance slots, body position (px), NaN = none
%     .first, .last   original frames covered (frames between two kept
%                 frames get the positions of the earlier one: mpdecimate
%                 dropped them because the image did not change)
%   Use groupActivity(..., 'Sleap', S) to compare.

    p = inputParser;
    p.addParameter('BodyNodes', {'tectum', 'left eye', 'right eye', 'gut'});
    p.addParameter('MinScore', 0);
    p.addParameter('FilesPerSec', 10);
    p.parse(varargin{:});
    opt = p.Results;
    if isstring(h5Folder), h5Folder = char(h5Folder); end
    if isstring(keptFolder), keptFolder = char(keptFolder); end

    vids = listVids(videos);
    H = indexH5(h5Folder);
    K = struct();
    if ~isempty(keptFolder), K = indexKept(keptFolder); end
    S = struct('video', {}, 'has', {}, 'kept', {}, 'x', {}, 'y', {}, 'first', {}, 'last', {});
    fprintf('SLEAP positions (%d .h5 files found):\n', numel(fieldnames(H)));
    nTot = 0; inst = [];
    for k = 1:numel(vids)
        key = videoKey(vids{k});
        s = struct('video', vids{k}, 'has', false, 'kept', [], 'x', [], 'y', [], 'first', NaN, 'last', NaN);
        if ~isfield(H, key)
            fprintf('  %-40s no SLEAP data\n', shortName(vids{k}));
            S(end + 1) = s; %#ok<AGROW>
            continue
        end
        [cx, cy] = readBody(H.(key), opt);
        nSF = size(cx, 1);
        if isfield(K, key)
            kept = readKept(K.(key), opt.FilesPerSec);
            if numel(kept) ~= nSF
                error('sleapPositions:count', ['%s lists %d kept frames but %s has %d frames: the ', ...
                      'kept-frame log does not belong to the tracked video (other ffmpeg version ', ...
                      'or settings?).'], K.(key), numel(kept), H.(key), nSF);
            end
            gaps = diff(kept(:));
            run = median(gaps(gaps > 0));
            if isempty(run) || ~isfinite(run), run = 1; end
            s.last = kept(end) + run - 1;
        else
            v = VideoReader(vids{k});
            nV = numFrames(v);
            if nSF ~= nV
                error('sleapPositions:nokept', ['%s has %d frames, the video %d. The tracked ', ...
                      'video was probably decimated: give the folder with the _kept.txt logs ', ...
                      '(keptFrames.bat) as keptFolder.'], H.(key), nSF, nV);
            end
            kept = (1:nSF)';
            s.last = nSF;
        end
        s.has = true; s.kept = kept(:); s.x = cx; s.y = cy; s.first = kept(1);
        n = sum(isfinite(cx), 2);
        fprintf('  %-40s %6d SLEAP frames, original frames %d-%d, instances per frame: median %g (%.0f%% of frames with %d)\n', ...
                shortName(vids{k}), nSF, s.first, s.last, median(n), 100 * mean(n == mode(n)), mode(n));
        nTot = nTot + nSF; inst = [inst; n]; %#ok<AGROW>
        S(end + 1) = s; %#ok<AGROW>
    end
    if nTot == 0
        warning('sleapPositions:none', 'No SLEAP data matched any of the videos.');
    else
        fprintf('  all: %d SLEAP frames; instances per frame %s\n', nTot, histText(inst));
    end
end


% =========================================================================
function [cx, cy] = readBody(file, opt)
    tr = h5read(file, '/tracks');                 % frames x nodes x 2 x slots
    if ndims(tr) < 4, tr = reshape(tr, size(tr, 1), size(tr, 2), size(tr, 3), 1); end
    nodes = readStrings(file, '/node_names');
    sel = find(ismember(lower(strtrim(nodes)), lower(opt.BodyNodes)));
    if isempty(sel)
        warning('sleapPositions:nodes', 'None of the BodyNodes in %s (nodes: %s); using all nodes.', ...
                file, strjoin(nodes, ', '));
        sel = 1:numel(nodes);
    end
    cx = meanNan(tr(:, sel, 1, :), 2); cy = meanNan(tr(:, sel, 2, :), 2);
    cx = reshape(cx, size(tr, 1), []); cy = reshape(cy, size(tr, 1), []);
    if opt.MinScore > 0
        try
            sc = h5read(file, '/instance_scores');   % frames x slots in MATLAB order
            if size(sc, 1) ~= size(cx, 1), sc = sc'; end
            low = sc < opt.MinScore;
            cx(low) = NaN; cy(low) = NaN;
        catch
            warning('sleapPositions:score', 'No instance scores in %s; MinScore ignored.', file);
        end
    end
end


function kept = readKept(file, fps)
% Original frame numbers (1-based) kept by mpdecimate, from showinfo log.
    txt = fileread(file);
    tok = regexp(txt, 'Parsed_showinfo[^\n]*?pts_time:\s*([-\d.eE]+)', 'tokens');
    if isempty(tok), error('sleapPositions:keptlog', 'No showinfo lines in %s', file); end
    kept = round(cellfun(@(c) str2double(c{1}), tok) * fps) + 1;
    if any(diff(kept) <= 0), error('sleapPositions:keptorder', 'Kept frames in %s are not increasing.', file); end
    kept = kept(:);
end


function s = readStrings(file, ds)
    s = h5read(file, ds);
    if isstring(s), s = cellstr(s); end
    if ischar(s), s = cellstr(s); end
    s = cellfun(@(x) deblank(char(x(:)')), s, 'UniformOutput', false);
    s = s(:)';
end


function H = indexH5(folder)
    H = struct();
    f = findFiles(folder, '.h5');
    for i = 1:numel(f)
        try
            vp = readStrings(f{i}, '/video_path');
            key = videoKey(regexprep(vp{1}, '_edit(\.\w+)$', '$1'));
        catch
            [~, nm] = fileparts(f{i});                % no video path: use the file name
            key = videoKey(regexprep(nm, '(\.predictions|\.analysis|_edit)+$', ''));
        end
        if isfield(H, key)
            warning('sleapPositions:dup', 'Two .h5 files for %s: %s and %s; using the first.', key, H.(key), f{i});
        else
            H.(key) = f{i};
        end
    end
end


function K = indexKept(folder)
    K = struct();
    f = findFiles(folder, '_kept.txt');
    for i = 1:numel(f)
        [~, nm] = fileparts(f{i});
        K.(videoKey(regexprep(nm, '_kept$', ''))) = f{i};
    end
end


function key = videoKey(nameOrPath)
    nameOrPath = strrep(nameOrPath, '\', '/');
    [~, nm] = fileparts(nameOrPath);
    key = matlab.lang.makeValidName(lower(nm));
end


function out = findFiles(folder, suffix)
    out = {};
    L = dir(folder);
    for i = 1:numel(L)
        if any(strcmp(L(i).name, {'.', '..'})), continue; end
        pth = fullfile(folder, L(i).name);
        if L(i).isdir
            out = [out, findFiles(pth, suffix)]; %#ok<AGROW>
        elseif numel(L(i).name) >= numel(suffix) && strcmpi(L(i).name(end - numel(suffix) + 1:end), suffix)
            out{end + 1} = pth; %#ok<AGROW>
        end
    end
end


function vids = listVids(videos)
    if isstring(videos), videos = cellstr(videos); end
    if ischar(videos) && (exist(videos, 'dir') || any(videos == '*') || any(videos == ';'))
        L = aviDir(videos);                       % folder, pattern or list (aviDir.m)
        vids = fullfile({L.folder}, {L.name});
    elseif ischar(videos)
        vids = {videos};
    else
        vids = videos;
    end
end


function n = numFrames(v)
    try, n = v.NumFrames; catch, n = round(v.Duration * v.FrameRate); end
end


function m = meanNan(x, dim)
    n = sum(~isnan(x), dim);
    x(isnan(x)) = 0;
    m = sum(x, dim) ./ n;
    m(n == 0) = NaN;
end


function s = shortName(f)
    [~, n, e] = fileparts(f); s = [n e];
end


function t = histText(n)
    u = unique(n(:))'; t = '';
    for v = u, t = [t, sprintf('%d: %.0f%%  ', v, 100 * mean(n == v))]; end %#ok<AGROW>
end
