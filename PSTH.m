% Batch head-direction tuning for every session folder under the dataset root.
% Assumes each session has:
%   <root>/<session>/Data/Tracking_data.csv
%   <root>/<session>/Data/SpikeData.mat
%
% Output:
%   <root>/_results/<session>/occupancy_QC.png
%   <root>/_results/<session>/tuning_units_1to5.png  (linear)
%   <root>/_results/<session>/unit_###_polar.png     (polar)

%% ---- user config ----
% Paths are read from environment variables so this runs unmodified on any
% machine. Each falls back to a location beside this script, so a clone with the
% data next to it also works untouched.
thisDir = fileparts(mfilename('fullpath'));

% Folder holding the session subfolders. Override with DATASET_ROOT.
root = getenv('DATASET_ROOT');
if isempty(root)
    root = fullfile(thisDir, 'Dataset_3');
end

% TStoolbox supplies the tsdArray container and Range(). Override with
% TSTOOLBOX_PATH; ignored when TStoolbox is already on the MATLAB path.
tsToolbox = getenv('TSTOOLBOX_PATH');
if isempty(tsToolbox)
    tsToolbox = fullfile(thisDir, 'Dependencies', 'TStoolbox');
end

outRoot = fullfile(root, '_results');
nbins = 60;                  % 6° bins over [-180,180]
unitsToPlot = 1:5;           % change to 1:N later if you want all units
sessionPrefix = 'A';         % only folders starting with this are processed

%% ---- add dependencies once ----
if exist(tsToolbox, 'dir')
    addpath(genpath(tsToolbox));
    rehash toolboxcache
elseif isempty(which('Range'))
    error(['TStoolbox not found. Set the TSTOOLBOX_PATH environment variable to ' ...
           'its location, or add it to the MATLAB path yourself.\nLooked in: %s'], ...
          tsToolbox);
end

%% ---- fail early if the dataset root is wrong ----
if ~exist(root, 'dir')
    error(['Dataset root not found: %s\nSet the DATASET_ROOT environment variable ' ...
           'to the folder holding the session subfolders, or edit the fallback at ' ...
           'the top of this script.'], root);
end

% Ensure outRoot exists
if ~exist(outRoot,'dir'); mkdir(outRoot); end

%% ---- find session folders ----
D = dir(root);
names = {D.name};
isDir = [D.isdir];

% keep directories that are not . or .. and start with the session prefix
isSess = isDir & ~startsWith(names, '.') & startsWith(names, sessionPrefix);
sessNames = names(isSess);

if isempty(sessNames)
    warning('No session folders starting with "%s" found in %s', sessionPrefix, root);
end

for s = 1:numel(sessNames)
    sess = sessNames{s};
    dataDir = fullfile(root, sess, 'Data');
    trackingFile = fullfile(dataDir, 'Tracking_data.csv');
    spikeFile    = fullfile(dataDir, 'SpikeData.mat');

    if ~exist(trackingFile,'file') || ~exist(spikeFile,'file')
        fprintf('SKIP %s (missing Tracking_data.csv or SpikeData.mat)\n', sess);
        continue
    end

    fprintf('PROCESS %s\n', sess);

    try
        %% ---- make output folder (do this early) ----
        sessOut = fullfile(outRoot, sess);
        if ~exist(sessOut,'dir'); mkdir(sessOut); end

        %% ---- load tracking ----
        T = readmatrix(trackingFile);
        ttrk  = T(:,1);
        hddeg = T(:,4);  % 4th col in CSV

        % finite + unique + sorted (required for interp1)
        mf = isfinite(ttrk) & isfinite(hddeg);
        ttrk = ttrk(mf); hddeg = hddeg(mf);

        [ttrk, ia] = unique(ttrk, 'stable');
        hddeg = hddeg(ia);

        [ttrk, ord] = sort(ttrk);
        hddeg = hddeg(ord);

        if numel(ttrk) < 2
            fprintf('SKIP %s (not enough tracking samples)\n', sess);
            continue
        end

        % occupancy
        edges   = linspace(-180, 180, nbins+1);
        centers = (edges(1:end-1) + edges(2:end))/2;

        dt = median(diff(ttrk));
        if ~isfinite(dt) || dt <= 0
            fprintf('SKIP %s (bad dt from tracking timestamps)\n', sess);
            continue
        end

        occ = histcounts(hddeg, edges) * dt;   % seconds per bin

        %% ---- QC: occupancy vs head direction ----
        f_occ = figure('Visible','off');
        plot(centers, occ, 'k-'); xlim([-180 180]);
        xlabel('Head direction (deg)');
        ylabel('Occupancy (s/bin)');
        title(sprintf('%s: head-direction occupancy (QC)', sess));
        exportgraphics(f_occ, fullfile(sessOut,'occupancy_QC.png'), 'Resolution', 200);
        close(f_occ);

        %% ---- load spikes ----
        L = load(spikeFile);
        if ~isfield(L,'S')
            fprintf('SKIP %s (SpikeData.mat missing variable S)\n', sess);
            continue
        end

        Sarr = L.S;                   % tsdArray of units
        nUnits = length(Sarr);

        % choose units safely
        ulist = unitsToPlot(unitsToPlot <= nUnits);
        if isempty(ulist)
            fprintf('SKIP %s (no units in requested range)\n', sess);
            continue
        end

        %% ---- plot linear tuning curves for selected units ----
        f1 = figure('Visible','off');
        tiledlayout(numel(ulist), 1, 'TileSpacing','compact');

        rates = cell(numel(ulist),1);

        for k = 1:numel(ulist)
            i = ulist(k);

            tspk = Range(Sarr{i});
            tspk = tspk(tspk >= ttrk(1) & tspk <= ttrk(end));

            hd_spk = interp1(ttrk, hddeg, tspk, 'nearest', 'extrap');
            spkcnt = histcounts(hd_spk, edges);

            rate = spkcnt ./ max(occ, eps);    % Hz (spikes / seconds)
            rates{k} = rate;

            nexttile;
            plot(centers, rate, 'k-'); xlim([-180 180]);
            ylabel(sprintf('unit %d (Hz)', i));
        end

        xlabel('Head direction (deg)');
        exportgraphics(f1, fullfile(sessOut, sprintf('tuning_units_%dto%d.png', ulist(1), ulist(end))), 'Resolution', 200);
        close(f1);

        %% ---- polar plots (one per unit) with 0° at east ----
        cent360 = mod(centers, 360);
        [cent360, centOrd] = sort(cent360);
        th = deg2rad(cent360(:));
        th2 = [th; th(1)];

        for k = 1:numel(ulist)
            i = ulist(k);

            r = rates{k};
            r = r(centOrd);
            r2 = [r(:); r(1)];

            f2 = figure('Visible','off');
            polarplot(th2, r2, 'k-');

            pax = gca;
            pax.ThetaAxisUnits = 'degrees';
            pax.ThetaZeroLocation = 'right';      % 0° at east
            pax.ThetaDir = 'counterclockwise';

            title(sprintf('%s unit %d', sess, i));
            exportgraphics(f2, fullfile(sessOut, sprintf('unit_%03d_polar.png', i)), 'Resolution', 200);
            close(f2);
        end

    catch ME
        fprintf('ERROR %s: %s\n', sess, ME.message);
        % optionally: fprintf('%s\n', getReport(ME,'extended'));
        continue
    end
end

fprintf('Done. Results in: %s\n', outRoot);
