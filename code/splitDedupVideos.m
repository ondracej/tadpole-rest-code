function S = splitDedupVideos(dir2fps, cuts, anchors, varargin)
%SPLITDEDUPVIDEOS  Cut the true-rate videos made by dedupAvi at given frames
%of the ORIGINAL videos, and write the start time of every piece.
%
%   S = splitDedupVideos(dir2fps, cuts, anchors)
%   dir2fps  folder written by dedupAvi (holds dedup_log.mat)
%   cuts     n x 2 [originalVideoNumber originalFrame]: a new piece starts
%            at that frame (e.g. a time jump or a light switch)
%   anchors  m x 3 cell {originalVideoNumber, originalFrame, 'yyyy-mm-dd HH:MM:SS.FFF'}:
%            known real time of that original frame. Every piece gets its
%            time from the last anchor at or before it, counting 1/NewRate s
%            per image (images are continuous between anchors).
%   Options: 'FFmpeg' (default 'ffmpeg'), 'Out' xlsx (default
%            <dir2fps>\video_starts_2fps.xlsx).
%   Cut videos are moved to <dir2fps>\unsplit; pieces are named
%   <name>_a.avi, <name>_b.avi, ... Cutting copies the frames (no re-encoding).
%   Output S: table video, start, frames (also saved as the xlsx), plus the
%   time of every cut is printed for checking.
    p = inputParser;
    p.addParameter('FFmpeg', 'ffmpeg');
    p.addParameter('Out', '');
    p.parse(varargin{:}); opt = p.Results;
    dir2fps = char(dir2fps);
    L = load(fullfile(dir2fps, 'dedup_log.mat'));
    rate = L.opt.NewRate;
    outNames = L.D.output; nV = numel(outNames);
    kv = L.keptVideo(:)'; kf = L.keptFrame(:)';
    nKeep = arrayfun(@(v) sum(kv == v), 1:nV);
    % anchors as global 2-fps index + time
    aG = zeros(1, size(anchors, 1)); aT = aG;
    for a = 1:size(anchors, 1)
        [~, aG(a)] = idxOf(kv, kf, anchors{a, 1}, anchors{a, 2});
        aT(a) = datenum(anchors{a, 3}, 'yyyy-mm-dd HH:MM:SS.FFF');
    end
    [aG, o] = sort(aG); aT = aT(o);
    timeOf = @(g) aT(find(aG <= g, 1, 'last')) + (g - aG(find(aG <= g, 1, 'last'))) / rate / 86400;
    if any(aG > 1) && aG(1) > 1, error('splitDedupVideos:anchor', 'The first anchor must be at the first image.'); end

    names = {}; starts = []; counts = [];
    unsplit = fullfile(dir2fps, 'unsplit');
    for v = 1:nV
        src = fullfile(dir2fps, outNames{v});
        first = find(kv == v, 1);                          % global index of its first image
        c = cuts(cuts(:, 1) == v, 2)';
        if isempty(c)
            names{end + 1} = outNames{v}; starts(end + 1) = timeOf(first); counts(end + 1) = nKeep(v); %#ok<AGROW>
            continue
        end
        jl = sort(arrayfun(@(f) idxOf(kv, kf, v, f), c));
        bounds = [1, jl, nKeep(v) + 1];
        if ~exist(unsplit, 'dir'), mkdir(unsplit); end
        if exist(src, 'file') ~= 2
            src = fullfile(unsplit, outNames{v});           % already moved by an earlier run
        end
        [~, b] = fileparts(outNames{v});
        for q = 1:numel(bounds) - 1
            a1 = bounds(q); n = bounds(q + 1) - a1;
            nm = sprintf('%s_%c.avi', b, 'a' + q - 1); dst = fullfile(dir2fps, nm);
            cmd = sprintf('"%s" -nostdin -hide_banner -loglevel error -y -ss %.3f -i "%s" -frames:v %d -c copy "%s"', ...
                          opt.FFmpeg, (a1 - 1) / rate, src, n, dst);
            [status, msg] = system(cmd);
            if status ~= 0, error('splitDedupVideos:ffmpeg', 'ffmpeg failed for %s: %s', nm, msg); end
            got = aviInfo(dst);
            if got ~= n
                warning('splitDedupVideos:count', '%s: %d frames written, %d expected', nm, got, n);
            end
            fprintf('  %-48s images %6d-%6d of %s (%d)\n', nm, a1, a1 + n - 1, outNames{v}, n);
            names{end + 1} = nm; starts(end + 1) = timeOf(first + a1 - 1); counts(end + 1) = n; %#ok<AGROW>
        end
        if exist(fullfile(dir2fps, outNames{v}), 'file') == 2
            movefile(fullfile(dir2fps, outNames{v}), fullfile(unsplit, outNames{v}));
        end
    end
    fprintf('\n  cuts (real time):\n');
    for k = 1:size(cuts, 1)
        [~, g] = idxOf(kv, kf, cuts(k, 1), cuts(k, 2));
        fprintf('    video %d frame %d -> %s\n', cuts(k, 1), cuts(k, 2), datestr(timeOf(g), 'yyyy-mm-dd HH:MM:SS'));
    end
    fprintf('  end of the last image: %s\n', datestr(timeOf(numel(kv)) + 1 / rate / 86400, 'yyyy-mm-dd HH:MM:SS'));
    S = table(names(:), cellstr(datestr(starts(:), 'yyyy-mm-dd HH:MM:SS')), counts(:), ...
              'VariableNames', {'video', 'start', 'frames'});
    out = opt.Out; if isempty(out), out = fullfile(dir2fps, 'video_starts_2fps.xlsx'); end
    try, writetable(S, out); fprintf('  Saved %s\n', out); catch err, fprintf('  Could not write %s: %s\n', out, err.message); end
    disp(S)
end


function [jLocal, jGlobal] = idxOf(kv, kf, v, f)
% 2-fps index (within its video, and overall) of original frame f of video v
    jGlobal = find(kv == v & kf >= f, 1);
    if isempty(jGlobal)
        error('splitDedupVideos:frame', 'No image at or after frame %d in video %d', f, v);
    end
    jLocal = jGlobal - find(kv == v, 1) + 1;
end
