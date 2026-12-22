function D = dedupAvi(src, outDir, varargin)
%DEDUPAVI  Keep only the new images of a video in which images were saved
%several times (e.g. a camera taking 2 images/s but writing 10 files/s, with
%an unknown and changing number of copies kept). Each kept frame then stands
%for a fixed time (1/'NewRate' s), so the result is a true-rate video.
%
%   D = dedupAvi('G:\...\Videos', 'G:\...\Videos_2fps', 'Start', '2019-07-05 12:28:14')
%
%   One output video per input video (<name>_2fps.avi, Motion JPEG,
%   quality 95). A frame is kept when it differs from the last kept frame by
%   more than 'Threshold' grey levels (mean absolute difference, every 2nd
%   pixel). The differences of ALL consecutive frames are saved, so the
%   threshold can be checked: copies differ by ~0, new images by ~1 or more.
%
%   Options
%     'NewRate'    images per second of the camera (default 2)
%     'Start'      time of the first frame ('yyyy-mm-dd HH:MM:SS' or datenum).
%                  Then also written: <outDir>\video_starts_2fps.xlsx (video,
%                  start) for runSessions 'VideoStarts', start = Start +
%                  kept images before / NewRate.
%     'Threshold'  default 0.5
%     'Expected'   expected number of images (e.g. hours*3600*NewRate), for the check
%     'Write'      false: only check (counts, differences, joins), write no videos
%                  (outDir then only receives dedup_log.mat)
%   Output D: per input video: frames, kept, keptFraction, frames per real s.
%   Also saved: <outDir>\dedup_log.mat with, for every kept frame, its
%   source video and frame (keptVideo, keptFrame), and all differences.
    p = inputParser;
    p.addParameter('NewRate', 2);
    p.addParameter('Start', []);
    p.addParameter('Threshold', 0.5);
    p.addParameter('Expected', []);
    p.addParameter('Write', true);
    p.parse(varargin{:}); opt = p.Results;

    V = aviDir(src); nV = numel(V);
    if nV == 0, error('dedupAvi:none', 'No videos for %s', char(src)); end
    if ~exist(outDir, 'dir'), mkdir(outDir); end
    nIn = zeros(nV, 1); nKeep = nIn; outNames = cell(nV, 1);
    diffs = cell(nV, 1); keptVideo = cell(nV, 1); keptFrame = cell(nV, 1);
    last = [];
    for v = 1:nV
        f = fullfile(V(v).folder, V(v).name);
        [~, b] = fileparts(V(v).name);
        outNames{v} = [b '_2fps.avi'];
        fprintf('  %d/%d %s ', v, nV, V(v).name); drawnow; t0 = tic;
        R = VideoReader(f);
        if opt.Write
            W = VideoWriter(fullfile(outDir, outNames{v}), 'Motion JPEG AVI');
            W.FrameRate = opt.NewRate; W.Quality = 95; open(W);
        end
        d = zeros(1, 0); kf = zeros(1, 0); i = 0;
        while hasFrame(R)
            x = readFrame(R); i = i + 1;
            if size(x, 3) > 1, x = x(:, :, 1); end
            s = double(x(1:2:end, 1:2:end));
            if isempty(last)
                dd = Inf;
            else
                dd = mean(abs(s(:) - last(:)));
            end
            d(i) = dd; %#ok<AGROW>
            if dd > opt.Threshold
                if opt.Write, writeVideo(W, x); end
                last = s; kf(end + 1) = i; %#ok<AGROW>
            end
        end
        if opt.Write, close(W); end
        nIn(v) = i; nKeep(v) = numel(kf);
        diffs{v} = d; keptFrame{v} = kf; keptVideo{v} = v * ones(size(kf));
        fprintf('%d frames -> %d images (%.0f%% kept, %.2f frames per real s) (%.0f s)\n', ...
                i, nKeep(v), 100 * nKeep(v) / i, opt.NewRate * i / max(nKeep(v), 1), toc(t0));
    end
    D = table({V.name}', nIn, nKeep, nKeep ./ nIn, opt.NewRate * nIn ./ max(nKeep, 1), outNames, ...
              'VariableNames', {'video', 'frames', 'images', 'keptFraction', 'framesPerRealSecond', 'output'});
    all_d = [diffs{:}]; all_d = all_d(isfinite(all_d));
    edges = [0 0.1 0.25 0.5 0.75 1 1.5 2 3 Inf];
    cnt = histc(all_d, edges); cnt = cnt(1:end - 1);
    fprintf('\n  Differences between consecutive frames (grey levels): copies should sit near 0,\n  new images clearly above, with few in between:\n');
    for j = 1:numel(edges) - 1
        fprintf('    %5.2f - %-5.2f %9d\n', edges(j), edges(j + 1), cnt(j));
    end
    % largest jumps between consecutive images (joins, light switches)
    vv = []; ff = []; dd = [];
    for v = 1:nV
        dk = diffs{v}; ok = isfinite(dk) & dk > opt.Threshold;
        vv = [vv, v * ones(1, sum(ok))]; ff = [ff, find(ok)]; dd = [dd, dk(ok)]; %#ok<AGROW>
    end
    if ~isempty(dd)
        med = median(dd); [~, o] = sort(dd, 'descend');
        fprintf('\n  Largest changes between consecutive images (median for new images %.2f):\n', med);
        for j = o(1:min(8, end))
            fprintf('    video %d (%s) frame %6d: %6.2f%s\n', vv(j), V(vv(j)).name, ff(j), dd(j), ...
                    ternary(dd(j) > 10 * med, '   <- look: light switch or join?', ''));
        end
    end
    tot = sum(nKeep);
    fprintf('\n  %d images in total = %.2f h at %g images/s\n', tot, tot / opt.NewRate / 3600, opt.NewRate);
    if ~isempty(opt.Expected)
        fprintf('  expected %d -> %+.2f%% (missing images would make this negative)\n', ...
                opt.Expected, 100 * (tot - opt.Expected) / opt.Expected);
    end
    keptVideo = [keptVideo{:}]; keptFrame = [keptFrame{:}]; %#ok<NASGU>
    save(fullfile(outDir, 'dedup_log.mat'), 'D', 'diffs', 'keptVideo', 'keptFrame', 'opt');
    if ~isempty(opt.Start)
        t0d = opt.Start; if ischar(t0d) || isstring(t0d), t0d = datenum(char(t0d), 'yyyy-mm-dd HH:MM:SS'); end
        before = [0; cumsum(nKeep(1:end - 1))];
        st = t0d + before / opt.NewRate / 86400;
        S = table(outNames, cellstr(datestr(st, 'yyyy-mm-dd HH:MM:SS')), nKeep, ...
                  'VariableNames', {'video', 'start', 'frames'});
        out = fullfile(outDir, 'video_starts_2fps.xlsx');
        try, writetable(S, out); fprintf('  Saved %s\n', out); catch err, fprintf('  Could not write %s: %s\n', out, err.message); end
        fprintf('  end of the last video: %s\n', datestr(t0d + tot / opt.NewRate / 86400, 'yyyy-mm-dd HH:MM:SS'));
    end
end


function o = ternary(c, a, b)
    if c, o = a; else, o = b; end
end
