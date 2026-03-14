%% ==============================
% Načítanie LAS mračna bodov
% ==============================
lasFile = "C:\Users\marti\Desktop\DP\DATA\kolajnica_B_dobra_cast_1meter.las";
lasReader = lasFileReader(lasFile);
[ptCloud,~] = readPointCloud(lasReader);
XYZ = ptCloud.Location;
X = XYZ(:,1); Y = XYZ(:,2); Z = XYZ(:,3);
% uložiť pôvodné súradnice pre kontrolu
X_orig = X; Y_orig = Y; Z_orig = Z;
%{
% Vizualizácia mračna bodov
figure
pcshow(pointCloud(XYZ))
title('Pôvodné mračno bodov')
%}

%% ==============================
% PCA analýza pre určenie hlavného smeru koľajnice
% ==============================
XY = [X(:), Y(:)];               % rovina XY
mu = mean(XY,1);
XY_centered = XY - mu;           % centrovanie súradnic (*zachová súradnice po pca)
[coeff,~,~] = pca(XY_centered);    % pca - principal component analysis
dirVec = coeff(:,1);      % vlastný vektor > smer kolajnice
% skontrolovať aby bol smer na +X
if dot(dirVec, [1;0]) < 0
    dirVec = -dirVec;
end

%% ==============================
% Výpočet uhla na zrotovanie koľajnice
% ==============================
%alpha = atan2(dirVec(2),dirVec(1));   % uhol medzi smerom kolajnice a osi X
alpha = -0.683077399758887;            %... tento uhol je vypočítaný z celej dĺžky mračna, ak pri reze 5cm nesprávne natočenie

% ==============================
% Rotácia bodov kolaje aby boli rovnobežné s osou X
% ==============================
R = [ cos(alpha) sin(alpha);          % rotačná matica , dolný -sin lebo hore alpha je "-"
     -sin(alpha) cos(alpha)];
XY_Rotated_centered = (R * XY_centered')';    % rotácia bodov XY
XY_R = XY_Rotated_centered + mu;              % vrátiť hodnoty na centrované dáta (*)
XR = XY_R(:,1);
YR = XY_R(:,2);
ZR = Z(:);

% ==============================
% Vizualizácia rotovaného mračna
% ==============================
%{
ptCloud_R = pointCloud([XR YR ZR]);
figure
pcshow(ptCloud_R)
title("Mračno bodov po PCA rotácii (KP ∥ X) ")
xlabel("X")
ylabel("Y")
zlabel("Z")
%}

%% ==============================
% Tvorba rezov mračnom KP
% ==============================
X = XR; Y = YR; Z = ZR;            % aby som nepisal s "R"

% parametre rezu YZ (zvislý rez)
step      = 0.10;          % krok medzi stredmi rezov
thickness = 0.01;          % celková šírka rezu
Xmin = min(X); Xmax = max(X);

% vektor stredov rezov
slice_centers = Xmin : step : Xmax;
nSlices = length(slice_centers);
slices  = cell(nSlices,1);
half = thickness/2;         % polovičná šírka pre porovnanie

for i = 1:nSlices
    xi  = slice_centers(i);
    idx = abs(X - xi) <= half;   % body v rozsahu [xi-half, xi+half]
    YS = Y(idx);
    ZS = Z(idx);
    if isempty(YS)
        slices{i} = [];          % alebo ponechať prázdne
    else
        slices{i} = [YS(:) ZS(:)]; % zabezpečí stĺpcový tvar
    end
end

% ==============================
% Vizualizácia rezov
% ==============================
%{
figure; hold on; axis equal; view(3);
for i = 1:numel(slices)
    S = slices{i};
    if isempty(S), continue; end
    xi = slice_centers(i);
    % vykresli body v 3D (X constant)
    plot3(repmat(xi,size(S,1),1), S(:,1), S(:,2), '.', 'MarkerSize', 8);
end
xlabel('X'); ylabel('Y'); zlabel('Z'); title('Rezy v 3D');
hold off;
%}

% Vizualizácia konkrétneho rezu
k = 1; YZ = slices{k};
slice_width = step;     % šírka rezu (krok medzi stredmi)
slice_thickness = thickness; % hrúbka rezu
figure
scatter(YZ(:,1),YZ(:,2),5,'.')
xlabel('Y')
ylabel('Z')
title(['Rez koľajnice - slice ', num2str(k)])
set(gcf,'Name','Rez koľajnice','NumberTitle','off');
% Zobrazenie parametrov rezu v rohu grafu
param_text = {['Šírka: ', num2str(slice_width), ' m']};
xlim_vals = xlim;
ylim_vals = ylim;
text(xlim_vals(1) + 0.02*(xlim_vals(2)-xlim_vals(1)), ...
     ylim_vals(2) - 0.08*(ylim_vals(2)-ylim_vals(1)), ...
     param_text, 'FontSize',10, 'BackgroundColor','w', 'EdgeColor','k','Color','r');
axis equal
grid on

%{
%% ==============================
% SPÄTNÁ ROTÁCIA (Kontrola správnosti transformácie)
% ==============================
% Odstránenie posunu
XY_R_centered = XY_R - mu;
% Spätná rotácia
XY_Back_centered = (R' * XY_R_centered')';
% Vrátenie posunu
XY_Back = XY_Back_centered + mu;
X_back = XY_Back(:,1);
Y_back = XY_Back(:,2);
Z_back = ZR;
% Kontrola odchýlok spätnej rotácie (spätné VS pôvodné)
diff_X = max(abs(X_orig - X_back));
diff_Y = max(abs(Y_orig - Y_back));
fprintf('Max. rozdiel v X: %e m\n', diff_X);
fprintf('Max. rozdiel v Y: %e m\n', diff_Y);
tol = 1e-9;
if diff_X < tol && diff_Y < tol
    disp('Úspešná spätná rotácia');
else
    disp('Zistené nepresnosti  spätnej rotácie');
end
%}

%% ==============================
% Segmentácia koľajnice pomocou RANSAC
% ==============================
top_surfaces   = cell(nSlices,1);
left_surfaces  = cell(nSlices,1);
right_surfaces = cell(nSlices,1);

% Parametre pre RANSAC
num_iterations = 200;       % Počet iterácií algoritmu
distance_tol   = 0.003;     % Tolerancia pre inliers (3 mm - zodpovedá šumu)

for i = 1:nSlices           % Cyklus pre všetky rezy z rozdelého mračna
    S = slices{i};
    if isempty(S) || size(S,1) < 10
        continue
    end
    YS = S(:,1);
    ZS = S(:,2);

    % ==============================
    % Obmedzenie vyhľadávacieho priestoru
    % ==============================
    z_med = median(ZS);          % medián bodov na hlave
    idx_search = ZS > z_med;
    Y_search = YS(idx_search);
    Z_search = ZS(idx_search);
    if length(Y_search) < 5
        continue;
    end

    % ==============================
    % RANSAC pre nájdenie priamky hornej plochy
    % ==============================
    best_inliers_count = 0;
    best_line_params = [0, 0, 0]; % [A, B, C] pre rovnicu Ay + Bz + C = 0
    best_inlier_idx = false(length(Y_search), 1);
    pts = [Y_search, Z_search];
    n_pts = size(pts, 1);

    for iter = 1:num_iterations
        % a) Náhodný výber 2 bodov
        sample_idx = randperm(n_pts, 2);
        p1 = pts(sample_idx(1), :);
        p2 = pts(sample_idx(2), :);
        % Ošetrenie, aby body neboli totožné
        if norm(p2 - p1) < 1e-6
            continue;
        end
        % b) Výpočet parametrov priamky z dvoch bodov
        % Vektor smeru (dy, dz) a normála (A, B)
        dy = p2(1) - p1(1);
        dz = p2(2) - p1(2);
        A = -dz;
        B = dy;
        C = -(A * p1(1) + B * p1(2));
        % Normalizácia koeficientov (aby A^2 + B^2 = 1)
        norm_factor = sqrt(A^2 + B^2);
        A = A / norm_factor;
        B = B / norm_factor;
        C = C / norm_factor;
        % c) Výpočet kolmej vzdialenosti všetkých bodov od priamky
        % d = |A*y + B*z + C|
        distances = abs(A * Y_search + B * Z_search + C);
        % d) Identifikácia inliers
        current_inlier_idx = distances <= distance_tol;
        current_inliers_count = sum(current_inlier_idx);
        % e) Aktualizácia najlepšieho modelu
        % Pridávame aj podmienku, že hľadáme horizontálnu líniu (B by malo dominovať)
        % Uhol náklonu by nemal byť extrémny (napr. stena krčka)
        if current_inliers_count > best_inliers_count && abs(A/B) < 0.5
            best_inliers_count = current_inliers_count;
            best_line_params = [A, B, C];
            best_inlier_idx = current_inlier_idx;
        end
    end

    % ==============================
    % KROK 3: Klasifikácia bodov rezu (Hybridná metóda)
    % ==============================
    if best_inliers_count > 0
        % Parametre najlepšej priamky z RANSACu
        A = best_line_params(1); B = best_line_params(2); C = best_line_params(3);

        % 1. Výpočet teoretickej výšky priamky pre každé Y v celom reze
        % Rovnica: A*y + B*z + C = 0  =>  z = -(A*y + C) / B
        Z_line_theoretical = -(A * YS + C) / B;

        % 2. Geometrické parametre pre segmentáciu (nastaviteľné)
        h_hlavy   = 0.012;   % Hĺbka definujúca hornú plochu (12 mm pod ideálnou priamkou)
        noise_tol = 0.003;   % Tolerancia pre šum (3 mm nad priamkou - čokoľvek vyššie sa ignoruje)

        % 3. Orezanie Y-rozsahu podľa RANSAC inlierov
        % -- FIX: vylúčenie zaoblených hrán pri krajoch hlavy koľajnice --
        % RANSAC inlieri prirodzene pokrývajú iba plochú časť hlavy.
        % Percentily 5/95 odstrihnú zvyšné zaoblené okraje.
        y_inliers = Y_search(best_inlier_idx);
        y_low  = quantile(y_inliers, 0.05);   % ľavá hranica plochej časti
        y_high = quantile(y_inliers, 0.95);   % pravá hranica plochej časti

        % 4. Identifikácia hornej plochy:
        %    Z-podmienka (pôvodná) + Y-rozsah (nové) => čistá plochá plocha
        idx_top = (ZS >= (Z_line_theoretical - h_hlavy)) & ...
                  (ZS <= (Z_line_theoretical + noise_tol)) & ...
                  (YS >= y_low) & ...
                  (YS <= y_high);
        top_surfaces{i} = [YS(idx_top) ZS(idx_top)];

        % 5. Identifikácia bočných stien:
        %    a) body pod hĺbkou hlavy
        %    b) zaoblené hrany = body v Z-rozsahu hlavy, ale mimo plochej Y-zóny
        idx_below   = ZS < (Z_line_theoretical - h_hlavy);
        idx_rounded = (ZS >= (Z_line_theoretical - h_hlavy)) & ...
                      (ZS <= (Z_line_theoretical + noise_tol)) & ...
                      ((YS < y_low) | (YS > y_high));
        idx_side = idx_below | idx_rounded;
        Y_side = YS(idx_side);
        Z_side = ZS(idx_side);

        % 6. Rozdelenie na ľavú a pravú stranu
        % Použijeme Y-ťažisko iba z čistých inlierov RANSACu, čo je najpresnejší stred
        y_mid = mean(Y_search(best_inlier_idx));
        idx_left  = Y_side < y_mid;
        idx_right = Y_side >= y_mid;
        left_surfaces{i}  = [Y_side(idx_left)  Z_side(idx_left)];
        right_surfaces{i} = [Y_side(idx_right) Z_side(idx_right)];
    else
        % Ak RANSAC zlyhá na nedostatok bodov
        top_surfaces{i} = [];
        left_surfaces{i} = [];
        right_surfaces{i} = [];
    end
end

%% ==============================
% Vizualizácia segmentácie
% ==============================
nPerFig = 15;
nFigs = ceil(nSlices / nPerFig);

for f = 1:nFigs
    figure
    for p = 1:nPerFig
        k = (f-1)*nPerFig + p;
        if k > nSlices, break; end
        subplotRows = ceil(sqrt(nPerFig));
        subplotCols = ceil(nPerFig / subplotRows);
        subplot(subplotRows, subplotCols, p)
        hold on
        axis equal
        S_top   = top_surfaces{k};
        S_left  = left_surfaces{k};
        S_right = right_surfaces{k};
        if ~isempty(S_top)
            scatter(S_top(:,1), S_top(:,2), 10, 'r', 'filled')
        end
        if ~isempty(S_left)
            scatter(S_left(:,1), S_left(:,2), 10, 'b')
        end
        if ~isempty(S_right)
            scatter(S_right(:,1), S_right(:,2), 10, 'g')
        end
        title(sprintf('rez %d', k))
        axis tight
        grid on
        hold off
    end
    % Legenda v prvom subplote každej figury
    subplot(subplotRows, subplotCols, 1)
    legend({'horná plocha','ľavá stena','pravá stena'}, ...
           'Location','best','FontSize',7)
end
