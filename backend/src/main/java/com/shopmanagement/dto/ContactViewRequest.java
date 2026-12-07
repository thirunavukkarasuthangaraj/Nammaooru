package com.shopmanagement.dto;

import lombok.Data;

@Data
public class ContactViewRequest {
    private String postType;
    private Long postId;
    private String postTitle;
    private String sellerPhone;
    private Long ownerUserId; // post owner — fallback only; the server resolves the real owner from the post
    private String viewType;  // "VIEW" = opened the post, anything else/absent = tapped Call
}
