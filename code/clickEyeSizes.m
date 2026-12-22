function R = clickEyeSizes(src, varargin)
%CLICKEYESIZES  Measure tadpole size by hand: click both eyes of every animal
%in a few frames. Gives the same eye-distance summary as groupSizes (in each
%complete frame the animals are sorted by size; the median over frames per
%rank gives the smallest, 2nd smallest, ... animal; plus largest/smallest).
%
%   R = clickEyeSizes({'E:\...\day1_light.avi', 'E:\...\day3_light.avi'}, ...
%                     'Group', '10-A', 'NAnimals', 10, 'NFrames', 2)
%   R = clickEyeSizes('frame.png', 'Group', '5-B', 'NAnimals', 5, 'PxPerMm', 4.96)
%
%   src: a video, a cell of videos, or image files (screenshots).
%   Options
%     'Group'     label written to the output (default '')
%     'NAnimals'  animals in the group (default 10)
%     'NFrames'   frames per video, spread evenly over 5-95% of the file (default 4)
%     'PxPerMm'   scale; leave empty and calibrate on the jar floor in the GUI
%     'FloorMm'   diameter of the jar floor used for calibration (default 62)
%     'OutFile'   .xlsx to write (default <Group>_eyeSizes.xlsx in the current folder)
%
%   Mouse and keys
%     left click         an eye (two clicks = one animal; order does not matter)
%     right click, Backspace   undo the last click
%     scroll wheel       zoom in/out around the cursor;  R = full frame
%     N / P (or arrows)  next / previous frame
%     O                  other frame (1 min later; for clumped animals)
%   Calibrate: press "Calibrate", click 6 or more points on the edge of the
%   jar floor all round, then press "Finish calibration". One scale is used
%   for all files of one call, so call it separately for different cameras.
%
%   Work is autosaved after every animal (<OutFile>_autosave.mat) and can be
%   reloaded when you start again with the same OutFile. The .xlsx (sheets
%   Clicks, Ranks, Summary) is written by "Save + summary" and on closing.
%   R: struct with the same tables.

    p = inputParser;
    p.addParameter('Group', '');
    p.addParameter('NAnimals', 10);
    p.addParameter('NFrames', 4);
    p.addParameter('PxPerMm', []);
    p.addParameter('FloorMm', 62);
    p.addParameter('OutFile', '');
    p.parse(varargin{:}); opt = p.Results;
    if ischar(src) || isstring(src), src = cellstr(src); end
    src = src(:)';
    if isempty(opt.OutFile)
        g = regexprep(char(opt.Group), '[^\w-]', '');
        if isempty(g), g = 'group'; end
        opt.OutFile = fullfile(pwd, [g '_eyeSizes.xlsx']);
    end
    [od, on] = fileparts(opt.OutFile);
    matFile = fullfile(od, [on '_autosave.mat']);

    % ---- frames to measure
    vr = cell(1, numel(src));
    Fr = struct('file', {}, 'src', {}, 'idx', {}, 'n', {}, 'fps', {});
    for k = 1:numel(src)
        if ~isfile(src{k}), error('clickEyeSizes:file', 'File not found: %s', src{k}); end
        [~, ~, ext] = fileparts(src{k});
        if any(strcmpi(ext, {'.png', '.jpg', '.jpeg', '.tif', '.tiff', '.bmp'}))
            Fr(end + 1) = struct('file', src{k}, 'src', k, 'idx', NaN, 'n', 1, 'fps', NaN); %#ok<AGROW>
        else
            vr{k} = VideoReader(src{k});
            n = vr{k}.NumFrames;
            id = unique(max(1, round(linspace(0.05 * n, 0.95 * n, opt.NFrames))));
            for i = id
                Fr(end + 1) = struct('file', src{k}, 'src', k, 'idx', i, 'n', n, 'fps', vr{k}.FrameRate); %#ok<AGROW>
            end
        end
    end

    % ---- state
    P = zeros(0, 5);          % [frame x1 y1 x2 y2], one row per animal
    pend = [];                % first eye of an animal not yet finished
    circ = [];                % fitted floor circle [xc yc r]
    calPts = zeros(0, 2);
    pxPerMm = opt.PxPerMm;
    floorMm = opt.FloorMm;
    mode = 'click';
    stretch = false;
    cur = 1;
    I = [];
    hOv = gobjects(0);
    R = struct();

    if isfile(matFile)
        a = questdlg(sprintf('Load the clicks saved in\n%s ?', matFile), 'Resume', 'Yes', 'No, start again', 'Yes');
        if strcmp(a, 'Yes')
            L = load(matFile);
            [ok, where] = ismember({L.Fr.file}, src);
            if all(ok)
                Fr = L.Fr;
                for i = 1:numel(Fr), Fr(i).src = where(i); end
                P = L.P; circ = L.circ; floorMm = L.floorMm;
                if isempty(pxPerMm), pxPerMm = L.pxPerMm; end
            else
                warning('clickEyeSizes:resume', 'The saved clicks are for other files; starting again.');
            end
        end
    end

    % ---- window
    fig = figure('Name', ['Eye clicks  ' char(opt.Group)], 'NumberTitle', 'off', 'MenuBar', 'none', ...
        'ToolBar', 'none', 'Units', 'normalized', 'Position', [0.05 0.05 0.9 0.85], ...
        'Color', [0.94 0.94 0.94], 'Pointer', 'crosshair', ...
        'WindowScrollWheelFcn', @onScroll, 'WindowKeyPressFcn', @onKey, 'CloseRequestFcn', @onClose);
    ax = axes(fig, 'Units', 'normalized', 'Position', [0.01 0.07 0.98 0.85]);
    try, disableDefaultInteractivity(ax); ax.Toolbar.Visible = 'off'; catch, end %#ok<NOCOM>
    hStat = uicontrol(fig, 'Style', 'text', 'Units', 'normalized', 'Position', [0.01 0.925 0.98 0.07], ...
        'HorizontalAlignment', 'left', 'FontSize', 10, 'BackgroundColor', fig.Color);
    y0 = 0.012; h0 = 0.045;
    uicontrol(fig, 'Style', 'pushbutton', 'String', '< Prev (P)', 'Units', 'normalized', 'Position', [0.01 y0 0.08 h0], 'Callback', @(~, ~) step(-1));
    uicontrol(fig, 'Style', 'pushbutton', 'String', 'Next (N) >', 'Units', 'normalized', 'Position', [0.10 y0 0.08 h0], 'Callback', @(~, ~) step(1));
    uicontrol(fig, 'Style', 'pushbutton', 'String', 'Other frame (O)', 'Units', 'normalized', 'Position', [0.19 y0 0.10 h0], 'Callback', @(~, ~) otherFrame());
    hCal = uicontrol(fig, 'Style', 'pushbutton', 'String', 'Calibrate', 'Units', 'normalized', 'Position', [0.31 y0 0.11 h0], 'Callback', @(~, ~) toggleCalib());
    uicontrol(fig, 'Style', 'text', 'String', 'Floor diameter (mm):', 'Units', 'normalized', 'Position', [0.43 y0 0.09 h0 * 0.7], ...
        'HorizontalAlignment', 'right', 'BackgroundColor', fig.Color);
    hFloor = uicontrol(fig, 'Style', 'edit', 'String', num2str(floorMm), 'Units', 'normalized', 'Position', [0.525 y0 0.05 h0], 'Callback', @(~, ~) newFloor());
    uicontrol(fig, 'Style', 'pushbutton', 'String', 'Reset view (R)', 'Units', 'normalized', 'Position', [0.59 y0 0.09 h0], 'Callback', @(~, ~) resetView());
    hStr = uicontrol(fig, 'Style', 'checkbox', 'String', 'Stretch contrast', 'Units', 'normalized', 'Position', [0.69 y0 0.10 h0], ...
        'BackgroundColor', fig.Color, 'Callback', @(~, ~) toggleStretch());
    uicontrol(fig, 'Style', 'pushbutton', 'String', 'Save + summary', 'Units', 'normalized', 'Position', [0.83 y0 0.16 h0], ...
        'FontWeight', 'bold', 'Callback', @(~, ~) saveAll());

    showFrame(true);
    uiwait(fig);

    % ================= nested functions =================
    function showFrame(resetZoom)
        f = Fr(cur);
        if isnan(f.idx), img = imread(f.file); else, img = read(vr{f.src}, f.idx); end
        I = toGray(img);
        xl = ax.XLim; yl = ax.YLim;
        cla(ax);
        image(ax, I, 'CDataMapping', 'scaled', 'ButtonDownFcn', @onClick);
        colormap(ax, gray(256));
        hold(ax, 'on');
        ax.YDir = 'reverse'; ax.DataAspectRatio = [1 1 1];
        ax.XTick = []; ax.YTick = [];
        setCLim();
        if resetZoom, resetView(); else, ax.XLim = xl; ax.YLim = yl; end
        pend = [];
        drawOverlay(); updateStatus();
    end

    function setCLim()
        lim = [0 1];
        if stretch
            s = sort(I(:));
            lim = [s(max(1, round(0.01 * numel(s)))) s(round(0.995 * numel(s)))];
            if lim(2) <= lim(1), lim = [0 1]; end
        end
        ax.CLim = lim;
    end

    function drawOverlay()
        delete(hOv(isgraphics(hOv))); hOv = gobjects(0);
        Q = P(P(:, 1) == cur, 2:5);
        for i = 1:size(Q, 1)
            hOv(end + 1) = plot(ax, Q(i, [1 3]), Q(i, [2 4]), '-', 'Color', [1 0.85 0], 'LineWidth', 1, 'PickableParts', 'none'); %#ok<AGROW>
            hOv(end + 1) = plot(ax, Q(i, [1 3]), Q(i, [2 4]), '.', 'Color', [0 1 1], 'MarkerSize', 9, 'PickableParts', 'none'); %#ok<AGROW>
            hOv(end + 1) = text(ax, mean(Q(i, [1 3])), min(Q(i, [2 4])) - 3, num2str(i), 'Color', [1 0.85 0], ...
                'FontSize', 9, 'FontWeight', 'bold', 'HorizontalAlignment', 'center', 'VerticalAlignment', 'bottom', 'PickableParts', 'none'); %#ok<AGROW>
        end
        if ~isempty(pend)
            hOv(end + 1) = plot(ax, pend(1), pend(2), 'o', 'Color', [1 0.2 0.2], 'MarkerSize', 6, 'LineWidth', 1.2, 'PickableParts', 'none');
        end
        if strcmp(mode, 'calib') && ~isempty(calPts)
            hOv(end + 1) = plot(ax, calPts(:, 1), calPts(:, 2), '+', 'Color', [1 0.3 1], 'MarkerSize', 10, 'LineWidth', 1.2, 'PickableParts', 'none');
        end
        if ~isempty(circ)
            t = linspace(0, 2 * pi, 300);
            hOv(end + 1) = plot(ax, circ(1) + circ(3) * cos(t), circ(2) + circ(3) * sin(t), '--', 'Color', [1 0.3 1], 'PickableParts', 'none');
        end
    end

    function updateStatus(msg)
        f = Fr(cur); nA = sum(P(:, 1) == cur);
        [~, fn, fe] = fileparts(f.file);
        if isnan(f.idx), where = [fn fe]; else, where = sprintf('%s%s, frame %d of %d', fn, fe, f.idx, f.n); end
        if isempty(pxPerMm), sc = 'scale: NOT CALIBRATED'; else, sc = sprintf('scale: %.3f px/mm', pxPerMm); end
        ks = unique(P(:, 1));
        nDone = sum(arrayfun(@(k) sum(P(:, 1) == k) == opt.NAnimals, ks));
        if strcmp(mode, 'calib')
            l1 = sprintf('CALIBRATION: click the edge of the jar floor all round (%d points, need 5 or more), then press "Finish calibration".', size(calPts, 1));
        else
            l1 = sprintf('Animals on this frame: %d of %d%s', nA, opt.NAnimals, ...
                repmat('   - now click the second eye', 1, ~isempty(pend)));
            if nA > opt.NAnimals, l1 = [l1 '   - MORE THAN THE GROUP SIZE, undo one']; end
        end
        if nargin, l1 = [msg '   |   ' l1]; end
        l2 = sprintf('Frame %d/%d: %s   |   %s   |   complete frames: %d of %d', cur, numel(Fr), where, sc, nDone, numel(Fr));
        hStat.String = {l1, l2};
    end

    function onClick(~, ~)
        cp = ax.CurrentPoint(1, 1:2);
        st = fig.SelectionType;
        if strcmp(st, 'alt'), undo(); return; end
        if ~any(strcmp(st, {'normal', 'open'})), return; end
        if strcmp(mode, 'calib')
            calPts(end + 1, :) = cp;
        elseif isempty(pend)
            pend = cp;
        elseif hypot(cp(1) - pend(1), cp(2) - pend(2)) >= 1     % ignore a double click
            P(end + 1, :) = [cur pend cp]; pend = [];
            autosave();
        end
        drawOverlay(); updateStatus();
    end

    function undo()
        if strcmp(mode, 'calib')
            if ~isempty(calPts), calPts(end, :) = []; end
        elseif ~isempty(pend)
            pend = [];
        else
            k = find(P(:, 1) == cur, 1, 'last');
            if ~isempty(k), P(k, :) = []; autosave(); end
        end
        drawOverlay(); updateStatus();
    end

    function step(d)
        n = min(max(cur + d, 1), numel(Fr));
        if n ~= cur, cur = n; showFrame(true); end
    end

    function otherFrame()
        f = Fr(cur);
        if isnan(f.idx), updateStatus('Other frame works only for videos'); return; end
        if any(P(:, 1) == cur), updateStatus('Undo the clicks on this frame first'); return; end
        Fr(cur).idx = mod(f.idx - 1 + round(60 * f.fps), f.n) + 1;
        showFrame(true);
    end

    function toggleCalib()
        if strcmp(mode, 'click')
            mode = 'calib'; calPts = zeros(0, 2); pend = [];
            hCal.String = 'Finish calibration';
            resetView(); drawOverlay(); updateStatus();
            return
        end
        mode = 'click'; hCal.String = 'Calibrate';
        if size(calPts, 1) < 5
            calPts = zeros(0, 2); drawOverlay(); updateStatus('Calibration cancelled (fewer than 5 points)');
            return
        end
        [circ, rms] = fitCircle(calPts);
        calPts = zeros(0, 2);
        newFloor();
        updateStatus(sprintf('Floor circle: diameter %.1f px, fit error %.1f px', 2 * circ(3), rms));
    end

    function newFloor()
        v = str2double(hFloor.String);
        if ~(isfinite(v) && v > 0), hFloor.String = num2str(floorMm); return; end
        floorMm = v;
        if ~isempty(circ), pxPerMm = 2 * circ(3) / floorMm; end
        autosave(); drawOverlay(); updateStatus();
    end

    function toggleStretch()
        stretch = logical(hStr.Value); setCLim();
    end

    function resetView()
        ax.XLim = [0.5 size(I, 2) + 0.5]; ax.YLim = [0.5 size(I, 1) + 0.5];
    end

    function onScroll(~, evt)
        cp = ax.CurrentPoint(1, 1:2); xl = ax.XLim; yl = ax.YLim;
        if cp(1) < xl(1) || cp(1) > xl(2) || cp(2) < yl(1) || cp(2) > yl(2), return; end
        z = 1.25 ^ evt.VerticalScrollCount;
        ax.XLim = clampLim(cp(1) + (xl - cp(1)) * z, 0.5, size(I, 2) + 0.5);
        ax.YLim = clampLim(cp(2) + (yl - cp(2)) * z, 0.5, size(I, 1) + 0.5);
    end

    function onKey(~, evt)
        switch lower(evt.Key)
            case {'backspace', 'delete'}, undo();
            case {'n', 'rightarrow'}, step(1);
            case {'p', 'leftarrow'}, step(-1);
            case 'o', otherFrame();
            case 'r', resetView();
        end
    end

    function autosave()
        A = struct('P', P, 'Fr', Fr, 'circ', circ, 'pxPerMm', pxPerMm, 'floorMm', floorMm); %#ok<NASGU>
        A.Fr = Fr;                         % struct() would split a struct array
        save(matFile, '-struct', 'A');
    end

    function saveAll()
        [C, T, Info, txt] = eyeSummary(P, Fr, pxPerMm, opt.NAnimals, char(opt.Group));
        if isempty(C), updateStatus('Nothing to save yet'); return; end
        try
            if isfile(opt.OutFile), delete(opt.OutFile); end
            writetable(C, opt.OutFile, 'Sheet', 'Clicks');
            if ~isempty(T), writetable(T, opt.OutFile, 'Sheet', 'Ranks'); end
            writetable(Info, opt.OutFile, 'Sheet', 'Summary');
        catch err
            updateStatus(['NOT SAVED (close the file in Excel?): ' err.message]); return
        end
        fprintf('\n%s\n  -> %s\n', txt, opt.OutFile);
        if ~isempty(T), disp(T); end
        R = struct('Clicks', C, 'Ranks', T, 'Summary', Info, 'PxPerMm', pxPerMm, 'File', opt.OutFile);
        updateStatus(['Saved. ' txt]);
    end

    function onClose(~, ~)
        if ~isempty(P), autosave(); saveAll(); end
        delete(fig);
    end
end


% ================= local functions =================
function [C, T, Info, txt] = eyeSummary(P, Fr, pxPerMm, nA, group)
    C = table(); T = table(); Info = table(); txt = '';
    if isempty(P), return; end
    sc = pxPerMm; un = 'mm';
    if isempty(sc), sc = 1; un = 'px'; end
    fr = P(:, 1);
    d = hypot(P(:, 4) - P(:, 2), P(:, 5) - P(:, 3));
    animal = zeros(size(fr));
    for k = unique(fr)', i = find(fr == k); animal(i) = 1:numel(i); end
    file = cell(size(fr)); frame = zeros(size(fr));
    for i = 1:numel(fr)
        [~, fn, fe] = fileparts(Fr(fr(i)).file); file{i} = [fn fe]; frame(i) = Fr(fr(i)).idx;
    end
    C = table(repmat({group}, size(fr)), file, frame, animal, P(:, 2), P(:, 3), P(:, 4), P(:, 5), d, d / sc, ...
        'VariableNames', {'group', 'file', 'frame', 'animal', 'x1', 'y1', 'x2', 'y2', 'eyeDist_px', ['eyeDist_' un]});

    ks = unique(fr);
    comp = ks(arrayfun(@(k) sum(fr == k) == nA, ks));
    M = zeros(numel(comp), nA);
    for j = 1:numel(comp), M(j, :) = sort(d(fr == comp(j)))' / sc; end
    dm = d / sc;
    items = {'group'; 'unit'; 'px per mm'; 'animals clicked'; 'frames with clicks'; 'complete frames (all animals)'; ...
             'smallest clicked'; 'median clicked'; 'largest clicked'};
    vals = {group; un; num2str(pxPerMm); num2str(numel(d)); num2str(numel(ks)); num2str(numel(comp)); ...
            sprintf('%.2f', min(dm)); sprintf('%.2f', median(dm)); sprintf('%.2f', max(dm))};
    txt = sprintf('%s: %d animals clicked on %d frames (%d complete); eye distance %.2f-%.2f %s', ...
        group, numel(d), numel(ks), numel(comp), min(dm), max(dm), un);
    if ~isempty(comp)
        md = median(M, 1)'; q1 = quant(M, 0.25)'; q3 = quant(M, 0.75)';
        T = table((1:nA)', md, q1, q3, 'VariableNames', {'rank', ['median_' un], ['q25_' un], ['q75_' un]});
        items = [items; {'smallest animal (rank median)'; 'largest animal (rank median)'; 'largest / smallest'}];
        vals = [vals; {sprintf('%.2f', md(1)); sprintf('%.2f', md(end)); sprintf('%.2f', md(end) / md(1))}];
        txt = sprintf('%s; rank medians %.2f-%.2f %s, largest/smallest %.2f', txt, md(1), md(end), un, md(end) / md(1));
    end
    Info = table(items, vals, 'VariableNames', {'item', 'value'});
end

function q = quant(M, p)
% column quantiles, same method as prctile
    M = sort(M, 1); n = size(M, 1);
    pos = min(max(p * n + 0.5, 1), n);
    lo = floor(pos); hi = ceil(pos); w = pos - lo;
    q = (1 - w) * M(lo, :) + w * M(hi, :);
end

function [c, rms] = fitCircle(xy)
% algebraic (Kasa) circle fit: c = [xc yc r]
    x = xy(:, 1); y = xy(:, 2);
    a = [x y ones(size(x))] \ -(x .^ 2 + y .^ 2);
    xc = -a(1) / 2; yc = -a(2) / 2;
    r = sqrt(xc ^ 2 + yc ^ 2 - a(3));
    c = [xc yc r];
    rms = sqrt(mean((hypot(x - xc, y - yc) - r) .^ 2));
end

function I = toGray(img)
    I = double(img);
    if size(I, 3) == 3, I = mean(I, 3); end
    if isinteger(img), I = I / double(intmax(class(img)));
    elseif max(I(:)) > 1, I = I / max(I(:)); end
end

function lim = clampLim(lim, lo, hi)
    w = diff(lim);
    if w >= hi - lo, lim = [lo hi]; return; end
    if lim(1) < lo, lim = [lo lo + w]; end
    if lim(2) > hi, lim = [hi - w hi]; end
end
