function T = dlcInventory(folder, varargin)
%DLCINVENTORY  List the DeepLabCut result files (.csv) in a folder: which
%video, which model, which tracker, how many frames, how complete.
%   T = dlcInventory('G:\...\DLC')
%   Columns: video (name before 'DLC_'), model, tracker (el = ellipse,
%   sk = skeleton, bx = box tracklets; '' = per-frame detections only),
%   filtered, frames, hours (at 'FrameRate', default 2), animals,
%   present (mean fraction of frames in which an animal's Tectum is found),
%   presentMin/Max (worst/best animal), bodyparts, file.
%   Saved as dlc_inventory.xlsx in the folder. Searches subfolders too.
    p = inputParser;
    p.addParameter('FrameRate', 2);
    p.parse(varargin{:}); opt = p.Results;
    L = dir(fullfile(folder, '**', '*.csv'));
    L = L(~cellfun(@isempty, regexp({L.name}, 'DLC_', 'once')));
    n = numel(L);
    if n == 0, error('dlcInventory:none', 'No DeepLabCut .csv files under %s', folder); end
    video = cell(n, 1); model = video; tracker = video; bps = video; file = video;
    filt = false(n, 1); frames = zeros(n, 1); animals = frames; pres = nan(n, 1); pMin = pres; pMax = pres;
    for k = 1:n
        f = fullfile(L(k).folder, L(k).name); file{k} = f;
        tok = regexp(L(k).name, '^(.*?)DLC_(.*?)(_(el|sk|bx))?(_filtered)?\.csv$', 'tokens', 'once');
        if isempty(tok), tok = {L(k).name, '', '', '', ''}; end
        video{k} = tok{1}; model{k} = tok{2};
        tracker{k} = regexprep(tok{3}, '^_', ''); filt(k) = ~isempty(tok{end});
        fid = fopen(f); h = cell(1, 4);
        for r = 1:4, h{r} = strsplit(strtrim(fgetl(fid)), ','); end
        fclose(fid);
        isMulti = strcmpi(h{2}{1}, 'individuals');
        if isMulti, ind = h{2}(2:end); bp = h{3}(2:end); co = h{4}(2:end); nHead = 4;
        else, ind = repmat({'single'}, 1, numel(h{2}) - 1); bp = h{2}(2:end); co = h{3}(2:end); nHead = 3; end
        u = unique(ind, 'stable'); animals(k) = numel(u);
        bps{k} = strjoin(unique(bp, 'stable'), ' ');
        try
            M = readmatrix(f, 'NumHeaderLines', nHead);
        catch
            M = dlmread(f, ',', nHead, 0);
        end
        frames(k) = size(M, 1);
        ref = 'Tectum'; if ~any(strcmpi(bp, ref)), ref = bp{1}; end
        fr = nan(1, numel(u));
        for a = 1:numel(u)
            j = find(strcmp(ind, u{a}) & strcmpi(bp, ref) & strcmp(co, 'x'), 1);
            if ~isempty(j), fr(a) = mean(isfinite(M(:, j + 1))); end
        end
        pres(k) = mean(fr, 'omitnan'); pMin(k) = min(fr); pMax(k) = max(fr);
    end
    T = table(video, model, tracker, filt, frames, frames / opt.FrameRate / 3600, animals, ...
              round(pres, 2), round(pMin, 2), round(pMax, 2), bps, file, ...
              'VariableNames', {'video', 'model', 'tracker', 'filtered', 'frames', 'hours', 'animals', ...
                                'present', 'presentMin', 'presentMax', 'bodyparts', 'file'});
    T = sortrows(T, {'video', 'model', 'tracker'});
    disp(T(:, 1:10))
    fprintf('%d files, %d different videos, %d models\n', n, numel(unique(T.video)), numel(unique(T.model)));
    out = fullfile(folder, 'dlc_inventory.xlsx');
    try, writetable(T, out); fprintf('Saved %s\n', out); catch err, fprintf('Could not save: %s\n', err.message); end
end
