function T = jarScaleAll(sheets, refJar, refPxPerMm, varargin)
%JARSCALEALL  Jar-edge scale for several groups in one go: jarMeasure on
%every sheet (click the outer jar edge once per session; sessions already
%measured are skipped), then jarScale, all sessions in one table, with the
%ones that differ from the reference flagged.
%
%   T = jarScaleAll({xls101, xls102, xls104, xls51, xls3T, xls105, xls54}, ...
%                   'G:\Tadpoles\6Tadpoles_Grp1\Results\6-1_20190722_17-10', 4.97, ...
%                   'Names', {'10-1','10-2','10-4','5-1','3-1','10-5','5-4'}, ...
%                   'Out', 'G:\Tadpoles\check\jar_scale.xlsx')
%
%   Options: 'Names' group labels; 'MaxPct' flag limit in % (default 3);
%   'Measure' false = only collect already measured sessions (no clicking);
%   'Out' xlsx for the table; 'RefSheet' sheet of the reference group
%   (xls61): its sessions are measured first, so the reference has a
%   clicked outer edge too.
%   A session that was not measured gets its scale from the drawn analysis
%   circle (marked * in 'from'); those are less reliable.
    p = inputParser;
    p.addParameter('Names', {});
    p.addParameter('MaxPct', 3);
    p.addParameter('Measure', true);
    p.addParameter('Out', '');
    p.addParameter('RefSheet', '');
    p.parse(varargin{:}); opt = p.Results;
    if ~iscell(sheets), sheets = {sheets}; end
    names = opt.Names;
    if isempty(names), names = cellfun(@(s) regexprep(fn(s), '_sessions.*$', ''), sheets, 'UniformOutput', false); end
    if ~isempty(opt.RefSheet) && opt.Measure
        fprintf('\n===== reference group =====\n');
        jarMeasure(opt.RefSheet);                      % clicks only if not yet measured
    end
    if exist(refJar, 'dir') && ~exist(fullfile(refJar, 'jar_outer.mat'), 'file')
        warning('jarScaleAll:ref', ['The reference %s has no jar_outer.mat, so the jar size comes from the drawn ' ...
                'circle. Pass ''RefSheet'', xls61 to click its outer edge first.'], refJar);
    end
    T = table();
    for k = 1:numel(sheets)
        fprintf('\n===== %s =====\n', names{k});
        if opt.Measure
            try
                jarMeasure(sheets{k});
            catch err
                fprintf('  jarMeasure failed: %s\n', err.message);
            end
        end
        try
            S = jarScale(refJar, refPxPerMm, sheets{k});
        catch err
            fprintf('  jarScale failed: %s\n', err.message); continue
        end
        S.group = repmat(names(k), height(S), 1);
        T = [T; S]; %#ok<AGROW>
    end
    if isempty(T), return; end
    T = movevars(T, 'group', 'Before', 1);
    dev = 100 * (T.pxPerMm / refPxPerMm - 1);
    T.devPct = round(dev, 1);
    K = 0.54;                                                        % rim -> bottom (see sessionPxPerMm)
    T.pxPerMmBottom = round(4.97 * (1 + K * (T.radiusPx / 308.3 - 1)), 3);
    T.flag = repmat({''}, height(T), 1);
    T.flag(abs(dev) > opt.MaxPct) = {'CHECK'};
    fromStr = string(T.from);
    T.flag(contains(fromStr, '*') & strcmp(T.flag, '')) = {'circle only'};
    fprintf('\n===== ALL SESSIONS (reference %.2f px/mm) =====\n', refPxPerMm); disp(T)
    nB = sum(strcmp(T.flag, 'CHECK'));
    fprintf('%d of %d sessions more than %g%% from the reference.\n', nB, height(T), opt.MaxPct);
    fprintf(['CHECK: camera closer/farther, or the clicks missed the outer edge - redo with\n', ...
             '       jarMeasure(sheet, ''Redo'', true) for that sheet if the clicks look wrong.\n']);
    if ~isempty(opt.Out)
        try, writetable(T, opt.Out); fprintf('Saved %s\n', opt.Out); catch err, fprintf('Could not save: %s\n', err.message); end
    end
end


function n = fn(p)
    [~, n] = fileparts(p);
end
