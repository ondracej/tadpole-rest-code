function [T, R] = readStamps(src, varargin)
%READSTAMPS  Read the time stamp burned into the frames (Matrox still-frame
%recordings: white text on a black box at the top left, e.g. "10-54- 5-189__1"
%= 10:54:05.189, frame counter 1) and get each video's true start time and
%frame rate.
%
%   T = readStamps('G:\...\videos', 'Date', '2019-07-12')
%
%   The first time, the enlarged stamp of a frame is shown and you type it
%   exactly as shown, spaces included (e.g. 10-54- 5-189__1). From that the
%   character grid and the shapes of the characters are learnt. Whenever a
%   later stamp contains a character not seen yet (or unclear), it is shown
%   and you type that one too - usually 2-4 stamps in total. The learnt
%   characters are saved (stamp_font.mat next to the videos) and reused.
%
%   Per video, 'Samples' frames are read (first, last and evenly between),
%   giving: start (time of frame 1), the true frame rate (frames / time
%   between first and last stamp), how regular the frame times are, and
%   whether the counter skips (dropped frames).
%
%   Options
%     'Date'      date of the first frame, 'yyyy-mm-dd' (the stamp has no
%                 date). Default: yyyymmdd in the first video's name or folder.
%                 Later dates follow from the clock passing midnight.
%     'Samples'   frames read per video (default 20)
%     'OutFile'   default <folder>\video_starts_stamps.xlsx (columns video,
%                 start, frames, fps, ... : usable as runSessions 'VideoStarts')
%     'Labels'    n x 3 cell {videoNumber, frame, 'typed stamp'} instead of
%                 typing (for repeats)
%     'Box'       [x y w h] of the stamp box (default: found automatically)
%   Output T: one row per video. R: every stamp read (video, frame, text,
%   time).
    p = inputParser;
    p.addParameter('Date', '');
    p.addParameter('Samples', 20);
    p.addParameter('OutFile', '');
    p.addParameter('Labels', {});
    p.addParameter('Box', []);
    p.parse(varargin{:}); opt = p.Results;

    V = aviDir(src); nV = numel(V);
    if nV == 0, error('readStamps:none', 'No videos for %s', char(src)); end
    files = fullfile({V.folder}, {V.name});
    day0 = parseDate(opt.Date, files{1});
    fontFile = fullfile(V(1).folder, 'stamp_font.mat');
    labels = opt.Labels;
    nF = zeros(nV, 1);
    for v = 1:nV, nF(v) = videoFrames(files{v}); end

    % ---- stamp box and character grid -----------------------------------
    F = [];
    if exist(fontFile, 'file') && isempty(opt.Box)
        F = load(fontFile); F = F.F;
        fprintf('Using the learnt stamp font in %s (delete it to start over)\n', fontFile);
    end
    if isempty(F)
        g = frameGray(files{1}, 1);
        box = opt.Box; if isempty(box), box = findBox(g); end
        F.box = box;
        crop = boxCrop(g, box);
        s = askStamp(crop, labels, 1, 1, 'first frame of the first video');
        [F.pitch, F.origin] = fitGrid(crop > 0, s);
        F.n = floor((size(crop, 2) - F.origin + 1) / F.pitch);   % all cells up to the right end of the crop
        F.chars = ''; F.glyphs = {};
        F = addGlyphs(F, crop, s);
        fprintf('Stamp box [%d %d %d %d], %d characters of %d px\n', F.box, F.n, F.pitch);
        save(fontFile, 'F');
    end

    % ---- read the stamps ------------------------------------------------
    R = struct('video', {}, 'frame', {}, 'text', {}, 'sec', {}, 'counter', {});
    for v = 1:nV
        idx = unique(round(linspace(1, nF(v), min(opt.Samples, nF(v)))));
        fprintf('  %d/%d %s (%d frames): ', v, nV, V(v).name, nF(v)); drawnow;
        for i = idx
            crop = boxCrop(frameGray(files{v}, i), F.box);
            [s, ok] = recognise(F, crop);
            if ~ok
                s = askStamp(crop, labels, v, i, sprintf('%s frame %d', V(v).name, i), s);
                F = addGlyphs(F, crop, s); save(fontFile, 'F');
            end
            [sec, cnt] = parseStamp(s);
            if isnan(sec)                                % unreadable format: ask once
                s = askStamp(crop, labels, v, i, sprintf('%s frame %d (could not be read: "%s")', V(v).name, i, s), s);
                F = addGlyphs(F, crop, s); save(fontFile, 'F');
                [sec, cnt] = parseStamp(s);
            end
            R(end + 1) = struct('video', v, 'frame', i, 'text', strtrim(s), 'sec', sec, 'counter', cnt); %#ok<AGROW>
        end
        fprintf('%s ... %s\n', R(find([R.video] == v, 1)).text, R(end).text);
    end

    % ---- clock -> date: a step back of more than an hour = next day --------
    sec = [R.sec]; dayAdd = zeros(size(sec));
    for k = 2:numel(sec)
        dayAdd(k) = dayAdd(k - 1) + (sec(k) < sec(k - 1) - 3600);
    end
    t = day0 + dayAdd + sec / 86400;
    for k = 1:numel(R), R(k).time = t(k); end

    % ---- per video -----------------------------------------------------
    st = nan(nV, 1); fps = st; resid = st; cntJump = st; gap = st; endT = st;
    for v = 1:nV
        w = [R.video] == v; fr = [R(w).frame]'; tv = t(w)'; cv = [R(w).counter]';
        st(v) = tv(1) - 0;                          % frame 1 is always read
        if numel(fr) >= 2 && tv(end) > tv(1)
            fps(v) = (fr(end) - fr(1)) / ((tv(end) - tv(1)) * 86400);
            pf = polyfit(fr, (tv - tv(1)) * 86400, 1);
            resid(v) = max(abs(polyval(pf, fr) - (tv - tv(1)) * 86400));
        end
        endT(v) = st(v) + (nF(v) / fps(v)) / 86400;
        if all(isfinite(cv)), cntJump(v) = (cv(end) - cv(1)) - (fr(end) - fr(1)); end
        if v > 1, gap(v) = (st(v) - endT(v - 1)) * 86400; end
    end
    T = table({V.name}', cellstr(datestr(st, 'yyyy-mm-dd HH:MM:SS')), nF, round(fps * 1e4) / 1e4, ...
              round(resid * 100) / 100, cntJump, round(gap * 10) / 10, ...
              'VariableNames', {'video', 'start', 'frames', 'fps', 'maxTimeErrorSec', 'counterSkips', 'gapSec'});
    fprintf('\n  %-45s %-19s %8s %8s %8s %8s %9s\n', 'video', 'start', 'frames', 'fps', 'irreg s', 'skips', 'gap s');
    for v = 1:nV
        fprintf('  %-45s %-19s %8d %8.4f %8.2f %8g %9s\n', V(v).name, T.start{v}, nF(v), fps(v), resid(v), ...
                cntJump(v), num2strNaN(gap(v)));
    end
    ok = isfinite(fps);
    if any(ok)
        fprintf('\n  frame rate: median %.4f, range %.4f-%.4f frames/s\n', median(fps(ok)), min(fps(ok)), max(fps(ok)));
        fprintf('  -> use fps %.4g in the sheet; every video''s start comes from its own stamp.\n', median(fps(ok)));
    end
    fprintf(['  irreg s = largest deviation of a stamp from a constant rate within the video;\n', ...
             '  skips = counter steps minus frame steps (> 0: frames dropped from the video);\n', ...
             '  gap s = start minus the end of the previous video.\n']);
    out = opt.OutFile; if isempty(out), out = fullfile(V(1).folder, 'video_starts_stamps.xlsx'); end
    try, writetable(T, out); fprintf('  Saved %s\n', out); catch err, fprintf('  Could not write %s: %s\n', out, err.message); end
end


% =========================================================================
function d = parseDate(given, file)
    if ~isempty(given), d = datenum(char(given), 'yyyy-mm-dd'); return; end
    tok = regexp(file, '(20\d{6})', 'tokens', 'once');
    if isempty(tok), error('readStamps:date', 'Give ''Date'' (yyyy-mm-dd): the stamp has no date and none is in the file name.'); end
    d = datenum(tok{1}, 'yyyymmdd');
    fprintf('Date of the first frame from the file name: %s\n', datestr(d, 'yyyy-mm-dd'));
end


function g = frameGray(file, i)
    f = readFrameSafe(file, i);
    g = double(f(:, :, 1));
end


function box = findBox(g)
% the black box at the top left. Its top and bottom edges are rows that are
% dark all along the box; text rows are interrupted by the bright letters.
    [h, w] = size(g);
    reg = g(1:round(h / 4), 1:round(w / 2));
    blk = reg < 60;
    runLen = zeros(size(reg, 1), 1); runStart = runLen;
    for r = 1:size(reg, 1)
        x = find(blk(r, :));
        if isempty(x), continue; end
        b = [0, find(diff(x) > 1), numel(x)];
        [runLen(r), k] = max(diff(b)); runStart(r) = x(b(k) + 1);
    end
    [m, r0] = max(runLen);
    if m < 30, error('readStamps:box', 'No stamp box found; give ''Box'' [x y w h].'); end
    cols = runStart(r0) + (0:m - 1);
    boxy = @(r) mean(reg(r, cols) < 60 | reg(r, cols) > 128) > 0.8 && mean(reg(r, cols) < 60) > 0.3;
    r1 = r0; while r1 > 1 && boxy(r1 - 1), r1 = r1 - 1; end
    r2 = r0; while r2 < size(reg, 1) && boxy(r2 + 1), r2 = r2 + 1; end
    box = [cols(1), r1, numel(cols), r2 - r1 + 1];
end


function r = longestRun(x)
    b = [0; find(diff(x(:)) > 1); numel(x)];
    [~, k] = max(diff(b));
    r = x(b(k) + 1:b(k + 1));
end


function c = boxCrop(g, box)
% text pixels (1 = bright) inside the black box. The crop reaches 3 box widths
% to the right, because the box grows with the frame counter; whatever lies
% right of the box's dark top edge in this frame is set to 0.
    cols = box(1):min(size(g, 2), box(1) + 3 * box(3) - 1);
    rows = box(2):box(2) + box(4) - 1;
    c = g(rows, cols) > 128;
    edge = g(box(2) + 1, cols) < 60;                   % row just inside the top of the box: dark all along
    right = find(~edge, 1) - 1; if isempty(right), right = numel(cols); end
    c(:, right + 1:end) = false;
end


function [pitch, origin] = fitGrid(c, s)
% character width and first-cell column that best fit the typed string
    colInk = sum(c, 1); W = numel(colInk);
    s = deblank(s); L = numel(s);
    best = Inf; pitch = NaN; origin = NaN;
    for pch = 5:16
        for o = 1:W - pch
            if o + L * pch - 1 > W + pch, continue; end
            cost = 0;
            inCell = false(1, W);
            for k = 1:L
                cols = o + (k - 1) * pch + (0:pch - 1); cols = cols(cols <= W);
                inCell(cols) = true;
                ink = sum(colInk(cols));
                if s(k) == ' ', cost = cost + ink;
                elseif ink == 0, cost = cost + 1000; end
            end
            cost = cost + sum(colInk(~inCell)) * 5;
            if cost < best, best = cost; pitch = pch; origin = o; end
        end
    end
end


function cells = cutCells(F, c)
    cells = cell(1, F.n);
    W = size(c, 2);
    for k = 1:F.n
        cols = F.origin + (k - 1) * F.pitch + (0:F.pitch - 1);
        x = false(size(c, 1), F.pitch);
        okc = cols >= 1 & cols <= W;
        x(:, okc) = c(:, cols(okc));
        cells{k} = x;
    end
end


function F = addGlyphs(F, c, s)
    if numel(s) > F.n
        error('readStamps:length', 'Typed %d characters, but only %d fit in the stamp area.', numel(s), F.n);
    end
    s = [s, blanks(F.n - numel(s))];
    cells = cutCells(F, c);
    for k = 1:F.n
        F.chars(end + 1) = s(k); F.glyphs{end + 1} = cells{k};
    end
end


function [s, ok] = recognise(F, c)
    cells = cutCells(F, c); s = blanks(F.n); ok = true;
    for k = 1:F.n
        x = cells{k};
        d = cellfun(@(g) mean(xor(g(:), x(:))), F.glyphs);
        [m, j] = min(d);
        s(k) = F.chars(j);
        if m > 0.06, ok = false; end            % nothing seen before looks like this
    end
end


function [sec, cnt] = parseStamp(s)
    % HH-MM-SS__counter or HH-MM-SS-mmm__counter (single digits padded with a space)
    tok = regexp(s, '^\s*(\d+)\s*-\s*(\d+)\s*-\s*(\d+)\s*(-\s*\d+)?\s*_+\s*(\d+)\s*$', 'tokens', 'once');
    if isempty(tok), sec = NaN; cnt = NaN; return; end
    ms = 0; if ~isempty(tok{4}), ms = str2double(regexprep(tok{4}, '[-\s]', '')); end
    v = [reshape(str2double(tok([1 2 3])), 1, []), ms, str2double(tok{5})];
    if v(1) > 23 || v(2) > 59 || v(3) > 59, sec = NaN; cnt = NaN; return; end
    sec = v(1) * 3600 + v(2) * 60 + v(3) + v(4) / 1000; cnt = v(5);
end


function s = askStamp(c, labels, v, i, what, guess)
    if nargin < 6, guess = ''; end
    for q = 1:size(labels, 1)
        if labels{q, 1} == v && labels{q, 2} == i, s = labels{q, 3}; return; end
    end
    h = figure('Name', 'Stamp', 'Color', 'w');
    imshow(kron(double(c), ones(6)), 'Border', 'tight');
    title(what, 'Interpreter', 'none');
    if ~isempty(guess), fprintf('\n  (read as "%s", not sure)', guess); end
    s = input(sprintf('\n  Type the stamp exactly as shown, spaces included: '), 's');
    if isgraphics(h), close(h); end
end


function t = num2strNaN(x)
    if isnan(x), t = '-'; else, t = sprintf('%+.1f', x); end
end
