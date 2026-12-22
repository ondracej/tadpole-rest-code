function cal = calibrateGrid(imgFiles, varargin)
%CALIBRATEGRID  Pixels per mm from still images of the jar over a
%calibration grid.
%
%   cal = calibrateGrid('G:\Tadpoles\calib\grid_setupA.png')
%   cal = calibrateGrid({'grid1.png', 'grid2.png'}, 'SquareMm', 5)
%
%   For each image you draw two lines along the grid, one horizontal-ish
%   and one vertical-ish, each spanning as many squares as you can (start
%   and end on a grid line), and type how many squares each line spans.
%   The spacing is then refined from the image itself: the brightness
%   profile along your line is periodic, and its autocorrelation gives the
%   grid period to a fraction of a pixel. If the profile is too unclear,
%   your click positions and count are used.
%
%   Result: cal.pxPerMm (mean of both directions and all images), the
%   value per direction and image, and how much they differ. Saved as
%   <first image>_calibration.mat (variable cal); pass it to
%   sleapIndividuals(..., 'PxPerMm', 'that.mat') or type the number.
%
%   Options
%     'SquareMm'   size of one grid square in mm (default 1)
%     'Lines'      scripted use: [x1 y1 x2 y2] per line, two rows per image
%     'Squares'    scripted use: squares spanned by each of those lines
%     'Out'        .mat file to save (default next to the first image)
%
%   Notes
%   - Take the grid image with the camera exactly where it was for the
%     recordings, and ideally with water in the jar: the water and the
%     jar bottom magnify the grid a little, as they do the animals.
%   - Animals higher in the water are slightly closer to the camera and
%     look a little larger; the error is about (water depth / 1.33) /
%     camera height, e.g. 3 cm water, camera 60 cm above: up to ~4%.
%   - A camera that moved needs its own calibration. If you know the
%     jar's inner diameter, it can serve as a second check (the circle
%     drawn in prepSessions gives its radius in pixels).

    p = inputParser;
    p.addParameter('SquareMm', 1);
    p.addParameter('Lines', []);
    p.addParameter('Squares', []);
    p.addParameter('Out', '');
    p.parse(varargin{:});
    opt = p.Results;
    if ischar(imgFiles) || isstring(imgFiles), imgFiles = cellstr(imgFiles); end
    scripted = ~isempty(opt.Lines);

    rows = {}; vals = [];
    for f = 1:numel(imgFiles)
        I = imread(imgFiles{f});
        if size(I, 3) == 3, I = rgb2gray_(I); end
        I = double(I);
        [~, nm, ext] = fileparts(imgFiles{f});
        for d = 1:2
            dirName = ternary(d == 1, 'horizontal', 'vertical');
            if scripted
                ln = opt.Lines(2 * (f - 1) + d, :); nSq = opt.Squares(2 * (f - 1) + d);
            else
                [ln, nSq] = askLine(I, sprintf('%s%s: draw a %s line along the grid', nm, ext, dirName));
                if isempty(ln), fprintf('  %s %s: skipped\n', nm, dirName); continue; end
            end
            len = hypot(ln(3) - ln(1), ln(4) - ln(2));
            rough = len / nSq;                                  % px per square from the clicks
            [per, q] = refinePeriod(I, ln, rough);
            if isnan(per)
                per = rough; how = 'clicks';
            else
                how = sprintf('image (peak %.2f)', q);
            end
            ppm = per / opt.SquareMm;
            vals(end + 1) = ppm; %#ok<AGROW>
            rows(end + 1, :) = {[nm ext], dirName, nSq, len, rough / opt.SquareMm, ppm, how}; %#ok<AGROW>
            fprintf('  %s %-10s %3d squares over %6.1f px: clicks %.3f px/mm, refined %.3f px/mm (%s)\n', ...
                    [nm ext], dirName, nSq, len, rough / opt.SquareMm, ppm, how);
        end
    end
    if isempty(vals), error('calibrateGrid:none', 'No lines measured.'); end

    cal.pxPerMm = mean(vals);
    cal.mmPerPx = 1 / cal.pxPerMm;
    cal.spreadPercent = 100 * (max(vals) - min(vals)) / cal.pxPerMm;
    cal.table = cell2table(rows, 'VariableNames', {'image', 'direction', 'squares', 'lengthPx', ...
                                                   'pxPerMmClicks', 'pxPerMm', 'refinedFrom'});
    cal.squareMm = opt.SquareMm; cal.images = imgFiles; cal.made = datestr(now);
    fprintf('\n=> %.3f px/mm (%.4f mm/px); measurements differ by %.1f%%\n', cal.pxPerMm, cal.mmPerPx, cal.spreadPercent);
    if cal.spreadPercent > 3
        fprintf(['   More than 3%%: the camera may look at the grid at an angle (horizontal and vertical ', ...
                 'differ), or the images are from different camera positions (use one calibration per setup).\n']);
    end
    out = opt.Out;
    if isempty(out)
        [d0, n0] = fileparts(imgFiles{1}); out = fullfile(d0, [n0 '_calibration.mat']);
    end
    save(out, 'cal');
    fprintf('   saved %s\n', out);
end


% =========================================================================
function [ln, nSq] = askLine(I, ttl)
    ln = []; nSq = NaN;
    fig = figure('Color', 'w', 'Name', 'calibrateGrid', 'NumberTitle', 'off');
    imshow(I, [prctile_(I(:), 1) prctile_(I(:), 99)], 'InitialMagnification', 'fit'); hold on
    title({ttl, 'start and end ON a grid line, as long as possible; double-click the line when done'}, 'Interpreter', 'none');
    h = drawline('Color', 'r');
    wait(h);
    if ~isvalid(h), close(fig); return; end
    P = h.Position; ln = [P(1, :) P(2, :)];
    a = inputdlg('How many squares does the line span?', 'Squares', 1);
    close(fig);
    if isempty(a) || isnan(str2double(a{1})) || str2double(a{1}) <= 0, ln = []; return; end
    nSq = str2double(a{1});
end


function [per, q] = refinePeriod(I, ln, rough)
% Grid period along the line from the autocorrelation of the brightness
% profile (sampled every 0.25 px, a 5-px wide strip). Uses the peak near the
% largest whole number of periods for precision.
    per = NaN; q = NaN;
    len = hypot(ln(3) - ln(1), ln(4) - ln(2));
    if rough < 3 || len < 4 * rough, return; end
    st = 0.25; s = (0:st:len)';
    u = [ln(3) - ln(1), ln(4) - ln(2)] / len; v = [-u(2), u(1)];
    prof = zeros(numel(s), 1);
    for w = -2:2
        x = ln(1) + s * u(1) + w * v(1); y = ln(2) + s * u(2) + w * v(2);
        prof = prof + interp2(I, x, y, 'linear', NaN);
    end
    prof(isnan(prof)) = mean(prof(isfinite(prof)));
    % remove slow trends (lighting) over ~2 periods
    win = max(3, round(2 * rough / st));
    prof = prof - movmean_(prof, win);
    n = numel(prof);
    ac = zeros(n, 1);
    for lag = 0:n - 1
        a = prof(1:n - lag); b = prof(1 + lag:n);
        ac(lag + 1) = sum(a .* b) / max(sqrt(sum(a .^ 2) * sum(b .^ 2)), eps);
    end
    % first peak near one period: quality check
    [p1, q] = peakNear(ac, rough / st, 0.25);
    if isnan(p1) || q < 0.2, per = NaN; return; end
    per1 = p1 * st;
    % peak near k periods (k as large as half the profile allows) for precision
    k = max(1, floor(0.5 * len / per1));
    [pk, qk] = peakNear(ac, k * per1 / st, 0.5 / k);
    if isnan(pk) || qk < 0.1, per = per1; else, per = pk * st / k; end
    if abs(per / rough - 1) > 0.15, per = NaN; end           % disagrees with the clicked count
end


function [pos, val] = peakNear(ac, centre, relWin)
% Highest local maximum of ac (lag = index - 1) within centre*(1 +- relWin),
% with parabolic interpolation; pos in lag units.
    pos = NaN; val = NaN;
    lo = max(2, floor(centre * (1 - relWin)) + 1); hi = min(numel(ac) - 1, ceil(centre * (1 + relWin)) + 1);
    if hi <= lo, return; end
    seg = lo:hi;
    isMax = ac(seg) >= ac(seg - 1) & ac(seg) >= ac(seg + 1);
    if ~any(isMax), return; end
    cand = seg(isMax); [val, j] = max(ac(cand)); i = cand(j);
    den = ac(i - 1) - 2 * ac(i) + ac(i + 1);
    off = 0; if den < 0, off = 0.5 * (ac(i - 1) - ac(i + 1)) / den; end
    pos = (i - 1) + off;
end


function m = movmean_(x, w)
    k = ones(w, 1) / w; m = conv(x, k, 'same');
    nrm = conv(ones(size(x)), k, 'same'); m = m ./ nrm;
end


function g = rgb2gray_(I)
    g = 0.299 * double(I(:, :, 1)) + 0.587 * double(I(:, :, 2)) + 0.114 * double(I(:, :, 3));
end


function v = prctile_(x, p)
    x = sort(x(isfinite(x))); v = x(max(1, min(numel(x), round(p / 100 * numel(x)))));
end


function out = ternary(c, a, b)
    if c, out = a; else, out = b; end
end
