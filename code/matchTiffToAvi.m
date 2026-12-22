function M = matchTiffToAvi(tiffs, avis, varargin)
%MATCHTIFFTOAVI  Find which video frame each raw camera image became.
%   M = matchTiffToAvi(tiffs, avis)
%   tiffs: folder, pattern or cell list of raw images (TIFF, JPG, PNG, BMP) (e.g. the Basler
%          files ..._20190705_122223796_000003504.tiff; their number = image
%          counter, 10 per second)
%   avis:  folder, pattern or list of the converted videos, in order
%   Every video frame is compared with every TIFF (mean absolute grey-value
%   difference on every 4th pixel); for each TIFF the best and second-best
%   matching frames are reported. A real match has a difference far below
%   the second best (frames change every 0.5 s as the animals move).
%   Options: 'Step', 4 (pixel step), 'MaxTiffs', 12 (only that many TIFFs,
%   spread over the list, one per new image).
%   Output M: table tiff, tiffNumber, video, frame, globalFrame, diff,
%   secondDiff.
    p = inputParser;
    p.addParameter('Step', 4);
    p.addParameter('MaxTiffs', 12);
    p.parse(varargin{:}); opt = p.Results;

    T = listImgs(tiffs);
    num = cellfun(@lastNumber, {T.name});           % last digit group of the name (counter)
    if all(isnan(num)), num = 1:numel(T); end
    [num, o] = sort(num); T = T(o);
    st = opt.Step;
    imgs = cell(1, numel(T)); good = true(1, numel(T));
    ws = warning('off', 'all');                       % damaged TIFFs warn before failing
    for k = 1:numel(T)
        try
            a = double(imread(fullfile(T(k).folder, T(k).name)));
        catch
            good(k) = false; continue
        end
        if size(a, 3) > 1, a = mean(a, 3); end
        imgs{k} = a(1:st:end, 1:st:end);
    end
    warning(ws);
    if any(~good)
        fprintf('  %d damaged TIFF(s) skipped: %s\n', sum(~good), strjoin({T(~good).name}, ', '));
        T = T(good); num = num(good); imgs = imgs(good);
    end
    if isempty(T), error('matchTiffToAvi:none', 'No readable TIFF images.'); end
    % keep one TIFF per new image (consecutive identical files carry no information)
    keep = true(1, numel(T));
    for k = 2:numel(T)
        if size(imgs{k}, 1) == size(imgs{k - 1}, 1) && mean(abs(imgs{k}(:) - imgs{k - 1}(:))) < 0.5
            keep(k) = false;
        end
    end
    idx = find(keep);
    if numel(idx) > opt.MaxTiffs, idx = idx(unique(round(linspace(1, numel(idx), opt.MaxTiffs)))); end
    T = T(idx); num = num(idx); imgs = imgs(idx); nT = numel(T);
    fprintf('%d raw images to look for (numbers %s)\n', nT, strjoin(arrayfun(@num2str, num, 'UniformOutput', false), ', '));

    V = aviDir(avis); nV = numel(V);
    best = inf(nT, 3); bestAt = zeros(nT, 3); g = 0; vidOf = zeros(1, 0); frOf = zeros(1, 0);
    for v = 1:nV
        f = fullfile(V(v).folder, V(v).name);
        fprintf('  %d/%d %s ', v, nV, V(v).name); drawnow; t0 = tic;
        R = VideoReader(f); i = 0;
        while hasFrame(R)
            x = double(readFrame(R)); i = i + 1; g = g + 1;
            if size(x, 3) > 1, x = mean(x, 3); end
            x = x(1:st:end, 1:st:end);
            vidOf(g) = v; frOf(g) = i; %#ok<AGROW>
            for k = 1:nT
                if ~isequal(size(x), size(imgs{k})), continue; end
                d = mean(abs(x(:) - imgs{k}(:)));
                if d < best(k, 3)
                    best(k, 3) = d; bestAt(k, 3) = g;
                    [best(k, :), o] = sort(best(k, :)); bestAt(k, :) = bestAt(k, o);
                end
            end
        end
        fprintf('%d frames (%.0f s)\n', i, toc(t0));
    end
    % the 2nd best is often a neighbouring copy of the same image: take the
    % best match more than 10 frames away as "second"
    second = nan(nT, 1);
    for k = 1:nT
        far = abs(bestAt(k, 2:3) - bestAt(k, 1)) > 10;
        if any(far), second(k) = best(k, 1 + find(far, 1)); end
    end
    vid = cell(nT, 1); fr = nan(nT, 1); gf = bestAt(:, 1);
    for k = 1:nT
        if gf(k) > 0, vid{k} = V(vidOf(gf(k))).name; fr(k) = frOf(gf(k)); else, vid{k} = ''; end
    end
    M = table({T.name}', num(:), vid, fr, gf, best(:, 1), second, ...
              'VariableNames', {'tiff', 'tiffNumber', 'video', 'frame', 'globalFrame', 'diff', 'secondDiff'});
    fprintf('\n  %-12s %-42s %8s %10s %7s %8s\n', 'tiff number', 'best video', 'frame', 'global', 'diff', '2nd far');
    for k = 1:nT
        fprintf('  %-12d %-42s %8d %10d %7.2f %8.2f\n', num(k), vid{k}, fr(k), gf(k), best(k, 1), second(k));
    end
    fprintf('  (a true match: diff a few grey levels, 2nd far clearly larger)\n');
end


function L = listImgs(src)
    if iscell(src)
        L = cellfun(@dir, src); return
    end
    src = char(src);
    if exist(src, 'dir')
        L = [dir(fullfile(src, '*.tif')); dir(fullfile(src, '*.tiff')); dir(fullfile(src, '*.jpg')); ...
             dir(fullfile(src, '*.jpeg')); dir(fullfile(src, '*.png')); dir(fullfile(src, '*.bmp'))];
    else, L = dir(src); end
    L = L(~[L.isdir]);
end


function n = lastNumber(name)
    [~, b] = fileparts(name);
    t = regexp(b, '(\d+)', 'tokens');
    if isempty(t), n = NaN; else, n = str2double(t{end}{1}); end
end
