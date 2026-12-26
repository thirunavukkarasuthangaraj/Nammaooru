import { Component, OnInit, ViewChild, ElementRef } from '@angular/core';
import { FormBuilder, FormGroup, Validators } from '@angular/forms';
import { Router, ActivatedRoute } from '@angular/router';
import { SwalService } from '@core/services/swal.service';
import { ProductService } from '@core/services/product.service';
import { ShopProductService } from '@core/services/shop-product.service';
import { ShopService } from '@core/services/shop.service';
import { ProductCategoryService } from '@core/services/product-category.service';
import { AuthService } from '@core/services/auth.service';
import { OfflineStorageService, OfflineProductCreation } from '@core/services/offline-storage.service';
import { MasterProductRequest, ShopProductRequest, ProductCategory, ProductStatus, ShopProductStatus } from '@core/models/product.model';
import { Shop, BusinessType, ShopStatus } from '@core/models/shop.model';
import { HttpClient } from '@angular/common/http';
import { MatDialog } from '@angular/material/dialog';
import { forkJoin, of } from 'rxjs';
import { switchMap, catchError, map } from 'rxjs/operators';
import { environment as envConfig } from '../../../../../environments/environment';
import { CategoryCreateDialogComponent, CategoryCreateDialogResult, syncOfflineCategories } from '../category-create-dialog/category-create-dialog.component';

@Component({
  selector: 'app-add-product',
  template: `
    <div class="add-product-container">
      <!-- Header -->
      <div class="page-header">
        <div class="header-left">
          <button mat-stroked-button routerLink="/shop-owner/my-products" class="back-button">
            <mat-icon>arrow_back</mat-icon>
            Back to Products
          </button>
          <div class="header-content">
            <h1 class="page-title">{{ isEditMode ? 'Edit Product' : 'Add New Product' }}</h1>
            <p class="page-subtitle">{{ isEditMode ? 'Update product information' : 'Add products to your shop inventory' }}</p>
          </div>
        </div>
      </div>

      <!-- Product Form -->
      <mat-card class="form-card">
        <mat-card-header>
          <mat-card-title>
            <mat-icon>{{ isEditMode ? 'edit' : 'add_box' }}</mat-icon>
            Product Information
          </mat-card-title>
        </mat-card-header>
        <mat-card-content>
          <form [formGroup]="productForm" (ngSubmit)="onSubmit()" class="product-form">
            <!-- Basic Information -->
            <div class="form-section">
              <h3 class="section-title">Basic Information</h3>
              
              <div class="form-row">
                <mat-form-field appearance="outline" class="full-width">
                  <mat-label>Product Name</mat-label>
                  <input matInput formControlName="name" placeholder="Enter product name">
                  <mat-error *ngIf="productForm.get('name')?.hasError('required')">
                    Product name is required
                  </mat-error>
                </mat-form-field>
              </div>

              <div class="form-row">
                <mat-form-field appearance="outline" class="half-width">
                  <mat-label>Category</mat-label>
                  <mat-select [value]="selectedRootCategoryId" (selectionChange)="onRootCategoryChange($event.value)">
                    <mat-option *ngFor="let category of rootCategories" [value]="category.id">
                      {{ category.name }}
                    </mat-option>
                    <mat-option [value]="'__NEW__'" class="add-new-category-option">
                      <mat-icon>add</mat-icon> Add New Category
                    </mat-option>
                  </mat-select>
                  <mat-error *ngIf="productForm.get('category')?.hasError('required')">
                    Category is required
                  </mat-error>
                </mat-form-field>

                <mat-form-field appearance="outline" class="half-width">
                  <mat-label>Brand</mat-label>
                  <input matInput formControlName="brand" placeholder="Enter brand name">
                </mat-form-field>
              </div>

              <div class="form-row" *ngIf="subcategoryOptions.length">
                <mat-form-field appearance="outline" class="half-width">
                  <mat-label>Subcategory</mat-label>
                  <mat-select [value]="selectedSubcategoryId" (selectionChange)="onSubcategoryChange($event.value)">
                    <mat-option [value]="''">None - keep under {{ getCategoryNameById(selectedRootCategoryId) }}</mat-option>
                    <mat-option *ngFor="let sub of subcategoryOptions" [value]="sub.id">
                      {{ sub.name }}
                    </mat-option>
                    <mat-option [value]="'__NEW__'" class="add-new-category-option">
                      <mat-icon>add</mat-icon> Add New Subcategory
                    </mat-option>
                  </mat-select>
                </mat-form-field>
              </div>

              <div class="form-row">
                <mat-form-field appearance="outline" class="full-width">
                  <mat-label>Description</mat-label>
                  <textarea matInput
                           formControlName="description"
                           placeholder="Enter product description"
                           rows="3"></textarea>
                </mat-form-field>
              </div>

              <div class="form-row">
                <mat-form-field appearance="outline" class="half-width">
                  <mat-label>Tamil Name</mat-label>
                  <input matInput formControlName="nameTamil" placeholder="தமிழ் பெயர்">
                  <mat-icon matPrefix>translate</mat-icon>
                  <mat-hint>Product name in Tamil for voice search</mat-hint>
                </mat-form-field>

                <mat-form-field appearance="outline" class="half-width">
                  <mat-label>Voice Search Tags</mat-label>
                  <input matInput formControlName="tags" placeholder="tea, chai, தேநீர்">
                  <mat-icon matPrefix>mic</mat-icon>
                  <mat-hint>Comma-separated tags (English and Tamil)</mat-hint>
                </mat-form-field>
              </div>
            </div>

            <!-- Pricing & Stock -->
            <div class="form-section">
              <h3 class="section-title">Pricing & Stock</h3>
              
              <div class="form-row">
                <mat-form-field appearance="outline" class="half-width">
                  <mat-label>Selling Price (₹)*</mat-label>
                  <input matInput type="number" formControlName="price" placeholder="0.00">
                  <mat-error *ngIf="productForm.get('price')?.hasError('required')">
                    Price is required
                  </mat-error>
                  <mat-error *ngIf="productForm.get('price')?.hasError('min')">
                    Price must be greater than 0
                  </mat-error>
                </mat-form-field>

                <mat-form-field appearance="outline" class="half-width">
                  <mat-label>Original Price / MRP (₹)</mat-label>
                  <input matInput type="number" formControlName="originalPrice" placeholder="0.00">
                  <mat-hint>For discounts: Set higher than selling price</mat-hint>
                </mat-form-field>
              </div>

              <div class="form-row">
                <mat-form-field appearance="outline" class="third-width">
                  <mat-label>Cost Price (₹)</mat-label>
                  <input matInput type="number" formControlName="costPrice" placeholder="0.00">
                </mat-form-field>

                <mat-form-field appearance="outline" class="third-width">
                  <mat-label>Unit*</mat-label>
                  <mat-select formControlName="unit">
                    <mat-option value="kg">Kilogram (kg)</mat-option>
                    <mat-option value="gram">Gram (g)</mat-option>
                    <mat-option value="liter">Liter (l)</mat-option>
                    <mat-option value="ml">Milliliter (ml)</mat-option>
                    <mat-option value="piece">Piece</mat-option>
                    <mat-option value="packet">Packet</mat-option>
                    <mat-option value="dozen">Dozen</mat-option>
                    <mat-option value="people">People (food pack - serves)</mat-option>
                  </mat-select>
                  <mat-error *ngIf="productForm.get('unit')?.hasError('required')">
                    Unit is required
                  </mat-error>
                </mat-form-field>
              </div>

              <div class="form-row">
                <mat-form-field appearance="outline" class="third-width">
                  <mat-label>Initial Stock</mat-label>
                  <input matInput type="number" formControlName="initialStock" placeholder="0">
                  <mat-error *ngIf="productForm.get('initialStock')?.hasError('required')">
                    Initial stock is required
                  </mat-error>
                  <mat-error *ngIf="productForm.get('initialStock')?.hasError('min')">
                    Stock must be 0 or greater
                  </mat-error>
                </mat-form-field>

                <mat-form-field appearance="outline" class="third-width">
                  <mat-label>Minimum Stock Alert</mat-label>
                  <input matInput type="number" formControlName="minStock" placeholder="0">
                </mat-form-field>

                <mat-form-field appearance="outline" class="third-width">
                  <mat-label>Maximum Stock</mat-label>
                  <input matInput type="number" formControlName="maxStock" placeholder="0">
                </mat-form-field>
              </div>
            </div>

            <!-- Product Details -->
            <div class="form-section">
              <h3 class="section-title">Product Details</h3>

              <div class="form-row">
                <mat-form-field appearance="outline" class="half-width">
                  <mat-label>SKU</mat-label>
                  <input matInput formControlName="sku" placeholder="Enter SKU"
                         (keydown.enter)="onBarcodeEnter($event, 'barcode1')">
                </mat-form-field>

                <mat-form-field appearance="outline" class="half-width">
                  <mat-label>Supplier</mat-label>
                  <input matInput formControlName="supplier" placeholder="Enter supplier name">
                </mat-form-field>
              </div>

              <div class="form-row">
                <mat-form-field appearance="outline" class="half-width">
                  <mat-label>Shelf Location</mat-label>
                  <input matInput formControlName="location" placeholder="e.g., Aisle 1, Shelf A">
                </mat-form-field>

                <mat-form-field appearance="outline" class="half-width">
                  <mat-label>Expiry Date</mat-label>
                  <input matInput [matDatepicker]="expiryPicker" formControlName="expiryDate">
                  <mat-datepicker-toggle matSuffix [for]="expiryPicker"></mat-datepicker-toggle>
                  <mat-datepicker #expiryPicker></mat-datepicker>
                </mat-form-field>
              </div>
            </div>

            <!-- Barcodes Section -->
            <div class="form-section">
              <h3 class="section-title">Product Barcodes</h3>

              <div class="form-row">
                <div class="barcode-field-group third-width">
                  <mat-form-field appearance="outline" class="full-width">
                    <mat-label>Barcode 1</mat-label>
                    <input matInput formControlName="barcode1" placeholder="Primary barcode (optional)"
                           #barcode1Input
                           (keydown.enter)="onBarcodeEnter($event, 'barcode2')">
                    <mat-icon matPrefix>qr_code</mat-icon>
                  </mat-form-field>
                  <button mat-mini-fab type="button" class="generate-single-btn" color="primary"
                          (click)="generateSingleBarcode('barcode1')" matTooltip="Generate Barcode 1">
                    <mat-icon>autorenew</mat-icon>
                  </button>
                </div>

                <div class="barcode-field-group third-width">
                  <mat-form-field appearance="outline" class="full-width">
                    <mat-label>Barcode 2</mat-label>
                    <input matInput formControlName="barcode2" placeholder="Secondary barcode (optional)"
                           #barcode2Input
                           (keydown.enter)="onBarcodeEnter($event, 'barcode3')">
                    <mat-icon matPrefix>qr_code</mat-icon>
                  </mat-form-field>
                  <button mat-mini-fab type="button" class="generate-single-btn" color="primary"
                          (click)="generateSingleBarcode('barcode2')" matTooltip="Generate Barcode 2">
                    <mat-icon>autorenew</mat-icon>
                  </button>
                </div>

                <div class="barcode-field-group third-width">
                  <mat-form-field appearance="outline" class="full-width">
                    <mat-label>Barcode 3</mat-label>
                    <input matInput formControlName="barcode3" placeholder="Tertiary barcode (optional)"
                           #barcode3Input
                           (keydown.enter)="onBarcodeEnter($event, 'done')">
                    <mat-icon matPrefix>qr_code</mat-icon>
                  </mat-form-field>
                  <button mat-mini-fab type="button" class="generate-single-btn" color="primary"
                          (click)="generateSingleBarcode('barcode3')" matTooltip="Generate Barcode 3">
                    <mat-icon>autorenew</mat-icon>
                  </button>
                </div>
              </div>
            </div>

            <!-- Product Image -->
            <div class="form-section">
              <h3 class="section-title">Product Image</h3>
              
              <div class="image-upload-section">
                <div class="image-preview" *ngIf="imagePreview">
                  <img [src]="imagePreview" alt="Product preview" class="preview-image">
                  <button mat-icon-button class="remove-image" (click)="removeImage()">
                    <mat-icon>close</mat-icon>
                  </button>
                </div>
                
                <div class="upload-area" *ngIf="!imagePreview" (click)="fileInput.click()">
                  <mat-icon class="upload-icon">cloud_upload</mat-icon>
                  <p class="upload-text">Click to upload product image</p>
                  <p class="upload-hint">Supported formats: JPG, PNG, WEBP (Max 5MB)</p>
                </div>
                
                <input #fileInput type="file" hidden accept="image/*" (change)="onImageSelected($event)">
                
                <div class="upload-actions" *ngIf="imagePreview">
                  <button mat-stroked-button type="button" (click)="fileInput.click()">
                    <mat-icon>edit</mat-icon>
                    Change Image
                  </button>
                </div>
              </div>
            </div>

            <!-- Settings -->
            <div class="form-section">
              <h3 class="section-title">Product Settings</h3>
              
              <div class="settings-row">
                <mat-checkbox formControlName="isActive">
                  Active (Available for sale)
                </mat-checkbox>
                
                <mat-checkbox formControlName="isFeatured">
                  Featured Product
                </mat-checkbox>
                
                <mat-checkbox formControlName="trackStock">
                  Track Stock Levels
                </mat-checkbox>
              </div>
            </div>

            <!-- Form Actions -->
            <div class="form-actions">
              <button mat-raised-button color="primary" type="submit" [disabled]="productForm.invalid || isLoading">
                <mat-spinner *ngIf="isLoading" diameter="20" style="margin-right: 8px;"></mat-spinner>
                <mat-icon *ngIf="!isLoading" style="margin-right: 8px;">save</mat-icon>
                {{ isEditMode ? 'Update Product' : 'Save Product' }}
              </button>
              
              <button mat-stroked-button type="button" (click)="saveDraft()" [disabled]="isLoading">
                <mat-icon style="margin-right: 8px;">draft</mat-icon>
                Save as Draft
              </button>
              
              <button mat-button type="button" (click)="resetForm()">
                <mat-icon style="margin-right: 8px;">refresh</mat-icon>
                Reset Form
              </button>
            </div>
          </form>
        </mat-card-content>
      </mat-card>
    </div>
  `,
  styles: [`
    .add-product-container {
      padding: 24px;
      background-color: #f5f5f5;
      min-height: calc(100vh - 64px);
    }

    .page-header {
      margin-bottom: 24px;
    }

    .header-left {
      display: flex;
      align-items: center;
      gap: 16px;
    }

    .back-button {
      min-width: auto;
      height: 40px;
    }

    .page-title {
      font-size: 2rem;
      font-weight: 600;
      margin: 0 0 4px 0;
      color: #1f2937;
    }

    .page-subtitle {
      font-size: 1rem;
      color: #6b7280;
      margin: 0;
    }


    .form-card {
      border-radius: 12px;
      box-shadow: 0 2px 8px rgba(0,0,0,0.1);
      max-width: 1000px;
      margin: 0 auto;
    }

    .form-card mat-card-header {
      background: #f8f9fa;
      margin: -16px -16px 24px -16px;
      padding: 16px;
      border-radius: 12px 12px 0 0;
    }

    .form-card mat-card-title {
      display: flex;
      align-items: center;
      gap: 8px;
      font-size: 1.2rem;
      font-weight: 500;
    }

    .product-form {
      display: flex;
      flex-direction: column;
      gap: 32px;
    }

    .form-section {
      display: flex;
      flex-direction: column;
      gap: 16px;
    }

    .section-title {
      font-size: 1.1rem;
      font-weight: 600;
      color: #374151;
      margin: 0 0 8px 0;
      padding-bottom: 8px;
      border-bottom: 2px solid #e5e7eb;
    }

    .barcode-field-group {
      display: flex;
      align-items: flex-start;
      gap: 6px;
    }

    .barcode-field-group mat-form-field {
      flex: 1;
    }

    .generate-single-btn {
      margin-top: 4px;
      width: 32px !important;
      height: 32px !important;
      min-width: 32px !important;
      min-height: 32px !important;
    }

    .generate-single-btn mat-icon {
      font-size: 18px;
      width: 18px;
      height: 18px;
    }

    .form-row {
      display: flex;
      gap: 16px;
      align-items: flex-start;
    }

    .full-width {
      width: 100%;
    }

    .half-width {
      flex: 1;
    }

    .third-width {
      flex: 1;
      min-width: 200px;
    }

    .image-upload-section {
      display: flex;
      flex-direction: column;
      gap: 16px;
    }

    .image-preview {
      position: relative;
      width: 200px;
      height: 200px;
      border-radius: 8px;
      overflow: hidden;
      border: 2px solid #e5e7eb;
    }

    .preview-image {
      width: 100%;
      height: 100%;
      object-fit: cover;
    }

    .remove-image {
      position: absolute;
      top: 8px;
      right: 8px;
      background: rgba(0,0,0,0.7);
      color: white;
    }

    .upload-area {
      display: flex;
      flex-direction: column;
      align-items: center;
      justify-content: center;
      width: 300px;
      height: 200px;
      border: 2px dashed #d1d5db;
      border-radius: 8px;
      cursor: pointer;
      transition: border-color 0.2s ease;
      background: #fafafa;
    }

    .upload-area:hover {
      border-color: #6366f1;
      background: #f8faff;
    }

    .upload-icon {
      font-size: 48px;
      width: 48px;
      height: 48px;
      color: #6b7280;
      margin-bottom: 8px;
    }

    .upload-text {
      font-weight: 500;
      color: #374151;
      margin: 0 0 4px 0;
    }

    .upload-hint {
      font-size: 0.8rem;
      color: #6b7280;
      margin: 0;
    }

    .upload-actions {
      display: flex;
      gap: 12px;
    }

    .settings-row {
      display: flex;
      flex-direction: column;
      gap: 12px;
    }

    .form-actions {
      display: flex;
      gap: 12px;
      margin-top: 16px;
      padding-top: 24px;
      border-top: 1px solid #e5e7eb;
    }

    .form-actions button {
      height: 48px;
    }

    /* Mobile Responsive */
    @media (max-width: 768px) {
      .add-product-container {
        padding: 16px;
      }

      .page-header {
        flex-direction: column;
        gap: 16px;
        text-align: center;
      }

      .form-row {
        flex-direction: column;
        gap: 12px;
      }

      .half-width, .third-width {
        width: 100%;
      }

      .page-title {
        font-size: 1.5rem;
      }

      .form-actions {
        flex-direction: column;
      }

      .upload-area {
        width: 100%;
      }

      .image-preview {
        width: 150px;
        height: 150px;
        align-self: center;
      }
    }
  `]
})
export class AddProductComponent implements OnInit {
  // ViewChild references for barcode fields
  @ViewChild('barcode1Input') barcode1Input!: ElementRef<HTMLInputElement>;
  @ViewChild('barcode2Input') barcode2Input!: ElementRef<HTMLInputElement>;
  @ViewChild('barcode3Input') barcode3Input!: ElementRef<HTMLInputElement>;

  productForm: FormGroup;
  isLoading = false;
  imagePreview: string | null = null;
  selectedFile: File | null = null;
  currentShop: Shop | null = null;
  productCategories: ProductCategory[] = [];
  // Category and Subcategory are shown as two separate, short dropdowns
  // instead of one long "Parent > Child" flattened list.
  selectedRootCategoryId: number | '' = '';
  selectedSubcategoryId: number | '' = '';
  subcategoryOptions: ProductCategory[] = [];
  isEditMode = false;
  editingProductId: number | null = null;

  categories = [
    'Groceries',
    'Vegetables',
    'Fruits',
    'Dairy Products',
    'Bakery Items',
    'Beverages',
    'Snacks',
    'Personal Care',
    'Household Items',
    'Frozen Foods'
  ];

  constructor(
    private fb: FormBuilder,
    private swal: SwalService,
    private router: Router,
    private route: ActivatedRoute,
    private productService: ProductService,
    private shopProductService: ShopProductService,
    private shopService: ShopService,
    private categoryService: ProductCategoryService,
    private authService: AuthService,
    private offlineStorage: OfflineStorageService,
    private httpClient: HttpClient,
    private categoryDialog: MatDialog
  ) {
    this.productForm = this.fb.group({
      name: ['', Validators.required],
      nameTamil: [''],
      tags: [''],
      category: ['', Validators.required],
      brand: [''],
      description: [''],
      price: ['', [Validators.required, Validators.min(0.01)]],
      originalPrice: [''],
      costPrice: [''],
      unit: ['', Validators.required],
      initialStock: ['', [Validators.required, Validators.min(0)]],
      minStock: [''],
      maxStock: [''],
      sku: [''],
      // Shop-level barcodes (all optional)
      barcode1: [''],
      barcode2: [''],
      barcode3: [''],
      supplier: [''],
      location: [''],
      expiryDate: [''],
      isActive: [true],
      isFeatured: [false],
      trackStock: [true]
    });
  }

  ngOnInit(): void {
    // Check if we're in edit mode
    this.route.params.subscribe(params => {
      if (params['id']) {
        const numericId = parseInt(params['id'], 10);
        if (!isNaN(numericId)) {
          this.isEditMode = true;
          this.editingProductId = numericId;
          this.loadProductForEdit(this.editingProductId);
        } else {
          console.error('Invalid product ID:', params['id']);
          this.swal.toast('Invalid product ID provided', 'error');
          this.router.navigate(['/shop-owner/my-products']);
        }
      }
    });

    this.loadInitialData();
    
    // Auto-generate SKU if not provided (only in add mode)
    if (!this.isEditMode) {
      this.productForm.get('name')?.valueChanges.subscribe(name => {
        if (name && !this.productForm.get('sku')?.value) {
          const sku = this.generateSKU(name);
          this.productForm.patchValue({ sku });
        }
      });
    }
  }

  private getShopId(): number {
    // First try to get from current_shop_id (set during login for shop owners)
    const storedShopId = localStorage.getItem('current_shop_id');
    if (storedShopId) {
      const shopId = parseInt(storedShopId, 10);
      if (!isNaN(shopId) && shopId > 0) {
        console.log('Using shop ID from current_shop_id:', shopId);
        return shopId;
      }
    }

    // Fallback: try user data
    const user = localStorage.getItem('shop_management_user') || localStorage.getItem('currentUser');
    if (user) {
      try {
        const userData = JSON.parse(user);
        if (userData.shopId && userData.shopId > 0) {
          console.log('Using shop ID from user data:', userData.shopId);
          return userData.shopId;
        }
      } catch (e) {
        console.error('Error parsing user data:', e);
      }
    }

    // No valid shop ID found - log error
    console.error('No valid shop ID found for current user! Products will not be created correctly.');
    return 0; // Return 0 to indicate no valid shop
  }

  private loadInitialData(): void {
    this.isLoading = true;

    // Get the correct shop ID for the logged in user
    const shopId = this.getShopId();

    // For shop owners, use a default shop context instead of API call
    const defaultShop: Shop = {
      id: shopId,
      name: 'My Shop',
      description: 'Default shop for product management',
      shopId: 'DEFAULT001',
      slug: 'my-shop',
      ownerName: 'Shop Owner',
      ownerEmail: 'owner@myshop.com',
      ownerPhone: '+1234567890',
      businessName: 'My Business',
      businessType: BusinessType.GROCERY,
      addressLine1: '123 Main Street',
      city: 'Default City',
      state: 'Default State',
      postalCode: '12345',
      country: 'India',
      latitude: 0,
      longitude: 0,
      minOrderAmount: 100,
      deliveryRadius: 5,
      freeDeliveryAbove: 500,
      commissionRate: 15,
      status: ShopStatus.APPROVED,
      isActive: true,
      isVerified: true,
      isFeatured: false,
      rating: 0,
      totalOrders: 0,
      totalRevenue: 0,
      productCount: 0,
      createdBy: 'system',
      updatedBy: 'system',
      createdAt: new Date(),
      updatedAt: new Date(),
      images: [],
      documents: []
    };

    this.currentShop = defaultShop;

    // Load categories from API (with offline fallback)
    this.loadCategories();
  }

  private cacheCategories(categories: ProductCategory[]): void {
    try {
      const toCache = categories.map(c => ({ id: c.id, name: c.name, slug: c.slug, fullPath: c.fullPath }));
      localStorage.setItem('cached_product_categories', JSON.stringify(toCache));
      // Also cache names list for edit dialog
      const names = categories.map(c => c.name).filter(n => !!n);
      localStorage.setItem('cached_product_category_names', JSON.stringify(names));
    } catch (e) {
      console.warn('Failed to cache categories:', e);
    }
  }

  private getCachedCategories(): ProductCategory[] {
    try {
      const cached = localStorage.getItem('cached_product_categories');
      if (cached) {
        const parsed = JSON.parse(cached);
        if (Array.isArray(parsed) && parsed.length > 0) {
          return parsed.map((c: any, index: number) => ({
            id: c.id,
            name: c.name,
            description: `${c.name} category`,
            slug: c.slug || c.name.toLowerCase().replace(/\s+/g, '-'),
            parentId: undefined,
            parentName: undefined,
            fullPath: c.fullPath || c.name,
            isActive: true,
            sortOrder: index,
            iconUrl: undefined,
            createdBy: 'system',
            createdAt: new Date().toISOString(),
            updatedAt: new Date().toISOString(),
            level: 0,
            subcategories: [],
            hasSubcategories: false,
            isRootCategory: true,
            productCount: 0,
            subcategoryCount: 0
          }));
        }
      }
    } catch (e) {
      console.warn('Failed to read cached categories:', e);
    }
    return [];
  }

  getCategoryNameById(categoryId: number | string): string {
    if (!categoryId) return '';
    const cat = this.productCategories.find(c => c.id === categoryId || c.id === Number(categoryId));
    return cat ? cat.name : String(categoryId);
  }

  /**
   * Load categories from API, with offline fallback to cached data
   */
  private loadCategories(): void {
    if (!navigator.onLine) {
      this.loadCategoriesFallback();
      return;
    }

    this.categoryService.getCategories(undefined, true, undefined, 0, 200).subscribe({
      next: (page) => {
        if (page && page.content && page.content.length > 0) {
          this.loadSubcategoriesFor(page.content);
        } else {
          this.loadCategoriesFallback();
          this.isLoading = false;
        }
      },
      error: (err) => {
        console.warn('Failed to load categories from API:', err);
        this.loadCategoriesFallback();
        this.isLoading = false;
      }
    });
  }

  // Root categories only show a "Category*" picker - subgroups shop owners create
  // (e.g. Rice Bag, Loose Rice under Rice) need to be selectable too, so fetch each
  // root's children and flatten them in right after their parent.
  private loadSubcategoriesFor(roots: ProductCategory[]): void {
    const withSubs = roots.filter(c => c.hasSubcategories);
    if (withSubs.length === 0) {
      this.productCategories = roots;
      this.cacheCategories(this.productCategories);
      this.isLoading = false;
      return;
    }

    forkJoin(
      withSubs.map(root =>
        this.categoryService.getSubcategories(root.id, true).pipe(
          catchError(() => of([] as ProductCategory[]))
        )
      )
    ).subscribe(subLists => {
      const flat: ProductCategory[] = [];
      const subsByParent = new Map<number, ProductCategory[]>();
      withSubs.forEach((root, i) => subsByParent.set(root.id, subLists[i]));

      roots.forEach(root => {
        flat.push(root);
        (subsByParent.get(root.id) || []).forEach(sub => flat.push(sub));
      });

      this.productCategories = flat;
      this.cacheCategories(this.productCategories);
      console.log('Loaded', this.productCategories.length, 'categories (incl. subgroups) from API');
      this.isLoading = false;
    });
  }

  private loadCategoriesFallback(): void {
    try {
      const cached = localStorage.getItem('cached_product_categories');
      if (cached) {
        this.productCategories = JSON.parse(cached);
        console.log('Loaded', this.productCategories.length, 'categories from cache');
        return;
      }
    } catch (e) {
      console.warn('Failed to load cached categories:', e);
    }
    this.productCategories = this.getDefaultCategories();
    console.log('Using default categories');
  }

  get rootCategories(): ProductCategory[] {
    return this.productCategories.filter(c => c.isRootCategory);
  }

  onRootCategoryChange(value: any): void {
    if (value === '__NEW__') {
      this.openCategoryDialog();
      return;
    }
    this.selectedRootCategoryId = value;
    this.selectedSubcategoryId = '';
    this.subcategoryOptions = this.productCategories.filter(c => c.parentId === value);
    this.productForm.patchValue({ category: value });
  }

  onSubcategoryChange(value: any): void {
    if (value === '__NEW__') {
      this.openCategoryDialog(this.selectedRootCategoryId as number);
      return;
    }
    this.selectedSubcategoryId = value;
    this.productForm.patchValue({ category: value || this.selectedRootCategoryId });
  }

  // Shared by both "+ Add New Category" (no parentId - creates a root category)
  // and "+ Add New Subcategory" (parentId set - creates it under that root).
  private openCategoryDialog(parentId?: number): void {
    const existingNames = this.productCategories.map(c => c.name);
    const parentOptions = this.productCategories
      .filter(c => c.isRootCategory)
      .map(c => ({ id: c.id, name: c.name }));

    const dialogRef = this.categoryDialog.open(CategoryCreateDialogComponent, {
      width: '420px',
      maxWidth: '95vw',
      data: { existingCategories: existingNames, parentOptions, defaultParentId: parentId ?? null },
      disableClose: false
    });

    dialogRef.afterClosed().subscribe((result: CategoryCreateDialogResult) => {
      if (!result?.name) return;

      const effectiveParentId = parentId ?? result.parentId;
      const parent = effectiveParentId ? this.productCategories.find(c => c.id === effectiveParentId) : undefined;
      const categoryObj: ProductCategory = {
        id: result.id || -(Date.now()),  // Negative temp ID for offline
        name: result.name,
        description: '',
        slug: result.slug || result.name.toLowerCase().replace(/\s+/g, '-'),
        parentId: parent?.id,
        parentName: parent?.name,
        fullPath: parent ? `${parent.fullPath || parent.name} > ${result.name}` : result.name,
        isActive: true,
        createdBy: 'system',
        createdAt: new Date().toISOString(),
        updatedAt: new Date().toISOString(),
        subcategories: [],
        hasSubcategories: false,
        isRootCategory: !parent,
        productCount: 0,
        subcategoryCount: 0
      };

      if (parent) {
        // Keep it grouped right under its parent instead of scattering it
        // to wherever an alphabetical sort would put it.
        let insertAt = this.productCategories.indexOf(parent) + 1;
        while (insertAt < this.productCategories.length && this.productCategories[insertAt].parentId === parent.id) {
          insertAt++;
        }
        this.productCategories.splice(insertAt, 0, categoryObj);
        parent.hasSubcategories = true;
        this.selectedRootCategoryId = parent.id;
        this.subcategoryOptions = this.productCategories.filter(c => c.parentId === parent.id);
        this.selectedSubcategoryId = categoryObj.id;
      } else {
        this.productCategories.push(categoryObj);
        this.productCategories.sort((a, b) => a.name.localeCompare(b.name));
        this.selectedRootCategoryId = categoryObj.id;
        this.subcategoryOptions = [];
        this.selectedSubcategoryId = '';
      }

      this.productForm.patchValue({ category: categoryObj.id });
      this.cacheCategories(this.productCategories);
    });
  }

  private loadProductForEdit(productId: number): void {
    // For demo purposes, load from mock data
    // In a real application, you would call an API to get the product details
    const mockProducts = [
      {
        id: 1,
        name: 'Organic Rice',
        category: 'Groceries',
        brand: 'Organic Farm',
        description: 'Premium quality organic rice',
        price: 120,
        stock: 50,
        unit: 'kg',
        sku: 'ORG-RICE-001',
        isActive: true,
        isFeatured: false,
        trackStock: true,
        image: 'data:image/svg+xml;base64,PHN2ZyB3aWR0aD0iMTUwIiBoZWlnaHQ9IjE1MCIgdmlld0JveD0iMCAwIDE1MCAxNTAiIGZpbGw9Im5vbmUiIHhtbG5zPSJodHRwOi8vd3d3LnczLm9yZy8yMDAwL3N2ZyI+CjxyZWN0IHdpZHRoPSIxNTAiIGhlaWdodD0iMTUwIiBmaWxsPSIjRjNGNEY2Ii8+Cjx0ZXh0IHg9Ijc1IiB5PSI3NSIgdGV4dC1hbmNob3I9Im1pZGRsZSIgZG9taW5hbnQtYmFzZWxpbmU9ImNlbnRyYWwiIGZpbGw9IiM5Q0EzQUYiIGZvbnQtZmFtaWx5PSJBcmlhbCIgZm9udC1zaXplPSIxOCI+UmljZTwvdGV4dD4KPC9zdmc+'
      },
      {
        id: 2,
        name: 'Fresh Tomatoes',
        category: 'Vegetables',
        brand: 'Fresh Farm',
        description: 'Farm fresh red tomatoes',
        price: 40,
        stock: 3,
        unit: 'kg',
        sku: 'FRS-TOM-002',
        isActive: true,
        isFeatured: false,
        trackStock: true,
        image: 'data:image/svg+xml;base64,PHN2ZyB3aWR0aD0iMTUwIiBoZWlnaHQ9IjE1MCIgdmlld0JveD0iMCAwIDE1MCAxNTAiIGZpbGw9Im5vbmUiIHhtbG5zPSJodHRwOi8vd3d3LnczLm9yZy8yMDAwL3N2ZyI+CjxyZWN0IHdpZHRoPSIxNTAiIGhlaWdodD0iMTUwIiBmaWxsPSIjRkVGMkYyIi8+Cjx0ZXh0IHg9Ijc1IiB5PSI3NSIgdGV4dC1hbmNob3I9Im1pZGRsZSIgZG9taW5hbnQtYmFzZWxpbmU9ImNlbnRyYWwiIGZpbGw9IiNEQzI2MjYiIGZvbnQtZmFtaWx5PSJBcmlhbCIgZm9udC1zaXplPSIxNiI+VG9tYXRvPC90ZXh0Pgo8L3N2Zz4='
      },
      {
        id: 3,
        name: 'Whole Wheat Bread',
        category: 'Bakery',
        brand: 'Healthy Bakery',
        description: 'Nutritious whole wheat bread',
        price: 35,
        stock: 25,
        unit: 'piece',
        sku: 'WW-BREAD-003',
        isActive: true,
        isFeatured: false,
        trackStock: true,
        image: 'data:image/svg+xml;base64,PHN2ZyB3aWR0aD0iMTUwIiBoZWlnaHQ9IjE1MCIgdmlld0JveD0iMCAwIDE1MCAxNTAiIGZpbGw9Im5vbmUiIHhtbG5zPSJodHRwOi8vd3d3LnczLm9yZy8yMDAwL3N2ZyI+CjxyZWN0IHdpZHRoPSIxNTAiIGhlaWdodD0iMTUwIiBmaWxsPSIjRkZGQkVCIi8+Cjx0ZXh0IHg9Ijc1IiB5PSI3NSIgdGV4dC1hbmNob3I9Im1pZGRsZSIgZG9taW5hbnQtYmFzZWxpbmU9ImNlbnRyYWwiIGZpbGw9IiNBRjY1MDkiIGZvbnQtZmFtaWx5PSJBcmlhbCIgZm9udC1zaXplPSIxNiI+QnJlYWQ8L3RleHQ+Cjwvc3ZnPg=='
      },
      {
        id: 4,
        name: 'Fresh Milk',
        category: 'Dairy',
        brand: 'Pure Dairy',
        description: 'Fresh pasteurized milk',
        price: 60,
        stock: 0,
        unit: 'liter',
        sku: 'FRS-MILK-004',
        isActive: false,
        isFeatured: false,
        trackStock: true,
        image: 'data:image/svg+xml;base64,PHN2ZyB3aWR0aD0iMTUwIiBoZWlnaHQ9IjE1MCIgdmlld0JveD0iMCAwIDE1MCAxNTAiIGZpbGw9Im5vbmUiIHhtbG5zPSJodHRwOi8vd3d3LnczLm9yZy8yMDAwL3N2ZyI+CjxyZWN0IHdpZHRoPSIxNTAiIGhlaWdodD0iMTUwIiBmaWxsPSIjRkNGRkZGIi8+Cjx0ZXh0IHg9Ijc1IiB5PSI3NSIgdGV4dC1hbmNob3I9Im1pZGRsZSIgZG9taW5hbnQtYmFzZWxpbmU9ImNlbnRyYWwiIGZpbGw9IiM2Mzc1OEYiIGZvbnQtZmFtaWx5PSJBcmlhbCIgZm9udC1zaXplPSIxOCI+TWlsazwvdGV4dD4KPC9zdmc+'
      }
    ];

    const product = mockProducts.find(p => p.id === productId);
    if (product) {
      this.productForm.patchValue({
        name: product.name,
        category: product.category,
        brand: product.brand,
        description: product.description,
        price: product.price,
        stock: product.stock,
        unit: product.unit,
        sku: product.sku,
        isActive: product.isActive,
        isFeatured: product.isFeatured,
        trackStock: product.trackStock
      });
      
      this.imagePreview = product.image;
    }
  }

  private getDefaultCategories(): ProductCategory[] {
    return this.categories.map((name, index) => ({
      id: index + 1,
      name: name,
      description: `${name} category`,
      slug: name.toLowerCase().replace(/\s+/g, '-'),
      parentId: undefined,
      parentName: undefined,
      fullPath: name,
      isActive: true,
      sortOrder: index,
      iconUrl: undefined,
      createdBy: 'system',
      createdAt: new Date().toISOString(),
      updatedAt: new Date().toISOString(),
      level: 0,
      subcategories: [],
      hasSubcategories: false,
      isRootCategory: true,
      productCount: 0,
      subcategoryCount: 0
    }));
  }

  private flattenCategories(categories: ProductCategory[]): ProductCategory[] {
    const flattened: ProductCategory[] = [];
    
    const flatten = (cats: ProductCategory[]) => {
      cats.forEach(cat => {
        flattened.push(cat);
        if (cat.subcategories && cat.subcategories.length > 0) {
          flatten(cat.subcategories);
        }
      });
    };
    
    flatten(categories);
    return flattened;
  }

  private generateSKU(name: string): string {
    const prefix = name.substring(0, 3).toUpperCase();
    const timestamp = Date.now().toString().slice(-6);
    return `${prefix}${timestamp}`;
  }

  /**
   * Generate a random barcode for a single field
   */
  async generateSingleBarcode(field: 'barcode1' | 'barcode2' | 'barcode3'): Promise<void> {
    let barcode = '';
    let attempts = 0;
    const maxAttempts = 10;

    while (attempts < maxAttempts) {
      barcode = this.generateRandomBarcode();
      const exists = await this.offlineStorage.isBarcodeExists(barcode);
      if (!exists) break;
      attempts++;
    }

    if (attempts >= maxAttempts) {
      this.swal.toast('Could not generate unique barcode. Please try again.', 'error');
      return;
    }

    this.productForm.patchValue({ [field]: barcode });
  }

  /**
   * Generate random barcodes for all three barcode fields
   * Format: 13-digit EAN-13 style barcode
   */
  generateBarcodes(): void {
    const barcode1 = this.generateRandomBarcode();
    const barcode2 = this.generateRandomBarcode();
    const barcode3 = this.generateRandomBarcode();

    this.productForm.patchValue({
      barcode1,
      barcode2,
      barcode3
    });

    this.swal.toast('Barcodes generated!', 'success');
  }

  private generateRandomBarcode(): string {
    // Generate 12 random digits
    let barcode = '';
    for (let i = 0; i < 12; i++) {
      barcode += Math.floor(Math.random() * 10).toString();
    }

    // Calculate check digit (EAN-13 algorithm)
    let sum = 0;
    for (let i = 0; i < 12; i++) {
      const digit = parseInt(barcode[i], 10);
      sum += i % 2 === 0 ? digit : digit * 3;
    }
    const checkDigit = (10 - (sum % 10)) % 10;

    return barcode + checkDigit;
  }

  /**
   * Handle Enter key on barcode/SKU fields - move to next field instead of submitting form
   */
  onBarcodeEnter(event: Event, nextField: string): void {
    event.preventDefault(); // Prevent form submission

    // Small delay to let scanner finish inputting
    setTimeout(() => {
      switch (nextField) {
        case 'barcode1':
          this.barcode1Input?.nativeElement?.focus();
          break;
        case 'barcode2':
          this.barcode2Input?.nativeElement?.focus();
          break;
        case 'barcode3':
          this.barcode3Input?.nativeElement?.focus();
          break;
        case 'done':
          // On last barcode field, just blur (don't submit)
          (event.target as HTMLElement)?.blur();
          break;
      }
    }, 50);
  }

  onImageSelected(event: any): void {
    const file = event.target.files[0];
    if (file) {
      // Validate file size (5MB)
      if (file.size > 5 * 1024 * 1024) {
        this.swal.toast('Image size must be less than 5MB', 'warning');
        return;
      }

      // Validate file type
      if (!file.type.startsWith('image/')) {
        this.swal.toast('Please select a valid image file', 'warning');
        return;
      }

      this.selectedFile = file;

      // Create preview
      const reader = new FileReader();
      reader.onload = (e) => {
        this.imagePreview = e.target?.result as string;
      };
      reader.readAsDataURL(file);
    }
  }

  removeImage(): void {
    this.imagePreview = null;
    this.selectedFile = null;
  }

  onSubmit(): void {
    if (this.productForm.valid && this.currentShop) {
      // Validate shop ID is valid
      if (!this.currentShop.id || this.currentShop.id === 0) {
        this.swal.toast('Shop information not available. Please log out and log in again.', 'error');
        return;
      }

      const formData = this.productForm.value;

      // Validate duplicate barcodes within same product
      const b1 = formData.barcode1?.trim() || '';
      const b2 = formData.barcode2?.trim() || '';
      const b3 = formData.barcode3?.trim() || '';

      if (b1 && b2 && b1.toLowerCase() === b2.toLowerCase()) {
        this.swal.toast('Barcode 1 and Barcode 2 cannot be the same.', 'warning');
        return;
      }
      if (b1 && b3 && b1.toLowerCase() === b3.toLowerCase()) {
        this.swal.toast('Barcode 1 and Barcode 3 cannot be the same.', 'warning');
        return;
      }
      if (b2 && b3 && b2.toLowerCase() === b3.toLowerCase()) {
        this.swal.toast('Barcode 2 and Barcode 3 cannot be the same.', 'warning');
        return;
      }

      // Validate barcodes against other products (SKU, barcode, barcode1/2/3)
      this.validateBarcodesAndSubmit(formData, b1, b2, b3);
    }
  }

  /**
   * Validate barcodes against existing products then submit
   */
  private async validateBarcodesAndSubmit(formData: any, b1: string, b2: string, b3: string): Promise<void> {
    // Check barcodes against existing products
    const barcodeValidationError = await this.offlineStorage.validateBarcodes(b1 || null, b2 || null, b3 || null);

    if (barcodeValidationError) {
      this.swal.toast(barcodeValidationError, 'error');
      return;
    }

    // Check if offline - save locally
    if (!navigator.onLine) {
      this.saveProductOffline(formData);
      return;
    }

    this.isLoading = true;

    // Sync any offline-created categories before creating the product
    await syncOfflineCategories(this.httpClient, envConfig.apiUrl);

    // Create master product request
    const masterProductRequest: MasterProductRequest = {
      name: formData.name,
      nameTamil: formData.nameTamil || '',
      tags: formData.tags || '',
      description: formData.description || '',
      sku: formData.sku,
      categoryId: formData.category,
      brand: formData.brand || '',
      baseUnit: formData.unit,
      status: formData.isActive ? ProductStatus.ACTIVE : ProductStatus.INACTIVE,
      isFeatured: formData.isFeatured || false,
      isGlobal: false // Shop-specific product
    };

    // Create the master product first
    this.productService.createMasterProduct(masterProductRequest)
        .pipe(
          switchMap(masterProduct => {
            // Create shop product request
            const shopProductRequest: ShopProductRequest = {
              masterProductId: masterProduct.id,
              price: formData.price,
              originalPrice: formData.originalPrice || formData.price || 0,
              costPrice: formData.costPrice || 0,
              stockQuantity: formData.initialStock || 0,
              minStockLevel: formData.minStock || 0,
              maxStockLevel: formData.maxStock || 0,
              trackInventory: formData.trackStock,
              status: formData.isActive ? ShopProductStatus.ACTIVE : ShopProductStatus.INACTIVE,
              isAvailable: formData.isActive,
              isFeatured: formData.isFeatured || false,
              customName: formData.name !== masterProduct.name ? formData.name : undefined,
              customDescription: formData.description !== masterProduct.description ? formData.description : undefined
            };

            // Add product to shop
            return this.shopProductService.addProductToShop(this.currentShop!.id, shopProductRequest)
              .pipe(
                switchMap(shopProduct => {
                  // Upload image if selected
                  if (this.selectedFile) {
                    const imageFormData = new FormData();
                    imageFormData.append('images', this.selectedFile);
                    return this.productService.uploadShopProductImages(
                      this.currentShop!.id, 
                      shopProduct.id, 
                      imageFormData
                    ).pipe(
                      map(() => shopProduct) // Return shop product after image upload
                    );
                  }
                  return of(shopProduct);
                })
              );
          }),
          catchError(error => {
            console.error('Error creating product:', error);
            this.isLoading = false;
            
            let errorMessage = 'Failed to create product. Please try again.';
            if (error.error?.message) {
              errorMessage = error.error.message;
            } else if (error.message) {
              errorMessage = error.message;
            }
            
            this.swal.toast(errorMessage, 'error');
            
            throw error;
          })
        )
        .subscribe({
          next: async (shopProduct) => {
            this.isLoading = false;

            // Invalidate POS cache so new product appears immediately when POS is opened
            localStorage.removeItem('pos_products_last_sync');
            localStorage.setItem('pos_products_changed', 'true');

            // Add new product to local cache for immediate display
            try {
              const newCachedProduct = {
                id: shopProduct.id,
                shopId: this.currentShop!.id,
                name: shopProduct.displayName || shopProduct.customName || formData.name,
                nameTamil: formData.nameTamil,
                price: shopProduct.price,
                originalPrice: shopProduct.originalPrice || shopProduct.price,
                costPrice: shopProduct.costPrice,
                stock: shopProduct.stockQuantity,
                trackInventory: formData.trackStock,
                isAvailable: shopProduct.isAvailable,
                sku: formData.sku || '',
                barcode: formData.barcode1 || '',
                barcode1: formData.barcode1 || '',
                barcode2: formData.barcode2 || '',
                barcode3: formData.barcode3 || '',
                category: formData.category || '',
                unit: formData.unit || 'piece',
                imageUrl: shopProduct.primaryImageUrl || '',
                tags: formData.tags ? formData.tags.split(',').map((t: string) => t.trim()) : []
              };
              await this.offlineStorage.addProductToCache(newCachedProduct);
              console.log('Added new product to local cache:', newCachedProduct);
            } catch (err) {
              console.warn('Failed to add product to cache:', err);
            }

            this.swal.toast('Product created and added to your shop successfully!', 'success');

            // Navigate back to products list
            this.router.navigate(['/shop-owner/my-products']);
          },
          error: () => {
            // Error already handled in catchError
          }
        });
  }

  saveDraft(): void {
    console.log('Saving as draft:', this.productForm.value);
    this.swal.toast('Product saved as draft', 'success');
  }

  resetForm(): void {
    this.productForm.reset();
    this.removeImage();
    this.productForm.patchValue({
      isActive: true,
      isFeatured: false,
      trackStock: true
    });
  }

  private markAllFieldsAsTouched(): void {
    Object.keys(this.productForm.controls).forEach(key => {
      this.productForm.get(key)?.markAsTouched();
    });
  }

  /**
   * Save product offline when no internet connection
   */
  private async saveProductOffline(formData: any): Promise<void> {
    if (!this.currentShop) {
      this.swal.toast('Shop information not available. Cannot save offline.', 'error');
      return;
    }

    this.isLoading = true;

    try {
      const offlineProduct: OfflineProductCreation = {
        offlineProductId: this.offlineStorage.generateOfflineProductId(),
        shopId: this.currentShop.id,
        name: formData.name?.trim() || '',
        nameTamil: formData.nameTamil?.trim() || '',
        customName: formData.name?.trim() || '',
        price: formData.price || 0,
        originalPrice: formData.originalPrice || formData.price || 0,
        costPrice: formData.costPrice || 0,
        stockQuantity: formData.initialStock || 0,
        minStockLevel: formData.minStock || 0,
        trackInventory: formData.trackStock !== false,
        barcode1: formData.barcode1?.trim() || '',
        barcode2: formData.barcode2?.trim() || '',
        barcode3: formData.barcode3?.trim() || '',
        sku: formData.sku?.trim() || '',
        categoryName: this.getCategoryNameById(formData.category) || '',
        categoryId: formData.category || undefined,
        unit: formData.unit || 'piece',
        tags: formData.tags?.trim() || '',
        isFeatured: formData.isFeatured || false,
        tempProductId: this.offlineStorage.generateTempProductId(),
        createdAt: new Date().toISOString(),
        synced: false
      };

      await this.offlineStorage.saveOfflineProductCreation(offlineProduct);

      // Also add to local cache for immediate display in My Products
      const tempId = offlineProduct.tempProductId!;
      const cachedProduct = {
        id: tempId,
        shopId: this.currentShop.id,
        name: offlineProduct.name,
        nameTamil: offlineProduct.nameTamil,
        price: offlineProduct.price,
        originalPrice: offlineProduct.originalPrice,
        costPrice: offlineProduct.costPrice,
        stock: offlineProduct.stockQuantity,
        trackInventory: offlineProduct.trackInventory,
        isAvailable: true,
        sku: offlineProduct.sku || '',
        barcode: offlineProduct.barcode1 || '',
        barcode1: offlineProduct.barcode1 || '',
        barcode2: offlineProduct.barcode2 || '',
        barcode3: offlineProduct.barcode3 || '',
        category: offlineProduct.categoryName || '',
        unit: offlineProduct.unit || 'piece',
        imageUrl: '',
        tags: offlineProduct.tags ? offlineProduct.tags.split(',').map(t => t.trim()) : []
      };
      await this.offlineStorage.addProductToCache(cachedProduct);

      // Invalidate POS cache so new product appears immediately when POS is opened
      localStorage.removeItem('pos_products_last_sync');
      localStorage.setItem('pos_products_changed', 'true');

      this.isLoading = false;
      this.swal.toast('Product saved offline. Will sync when online.', 'success');
      this.router.navigate(['/shop-owner/my-products']);

    } catch (error: any) {
      this.isLoading = false;
      const errorMessage = error?.message || 'Failed to save product offline.';
      this.swal.toast(errorMessage, 'error');
    }
  }
}